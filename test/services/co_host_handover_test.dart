import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/core/app_version.dart';
import 'package:match_addict/features/live/capabilities.dart';
import 'package:match_addict/features/live/co_host_mode.dart';
import 'package:match_addict/features/live/co_host_session.dart';
import 'package:match_addict/features/live/handover.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/schedule_tag.dart';
import 'package:match_addict/services/live/in_app_browser.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/sha256.dart';
import 'package:match_addict/services/live/tab_session.dart' hide CoHostCredential;
import 'package:match_addict/services/storage/co_host_store.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'co_host_fixture.dart';

/// Serah host (logic.md 22.8a). Sisi HP host lama: `HandoverController.handOver`, pelepasan, baris dialog; di sana
/// klaim HP ditunjuk ditiru langsung ke relay (R17/R18). Sisi HP co-host yang ditunjuk (CH-13, grup "sisi Rina"):
/// `HandoverController.claim` di atas `CoHostStore` + boot `finishInterruptedClaim`. Nama test = ID PRD (22.12).

/// Token host baru Rina (`H`, 64 hex) dan hash-nya untuk R17.
final _h = sha256Hex('rina-host-baru');

HandoverController _handover(CoHostWorld w) => w.host.c.read(handoverProvider.notifier);

/// Sesi tab baru untuk token co-host (R13 PIN benar); [active] = bendera turnamen berjalan HP itu.
Future<String> _bearer(CoHostWorld w, String token, String pin, {bool active = false}) async {
  final r = await w.setup.checkPin(garudaCode, token, pin: pin, app: appVersion, active: active);
  return '$token.${(r as LiveOk<({String session, int slot})>).value.session}';
}

/// 19O: v84 diakhiri dan Selesai di HP Andi (slot terakhir), Rina & Budi masih co-host, host sudah mengambil.
Future<void> _v84(
  CoHostWorld w,
  WidgetTester tester, {
  bool budiActive = false,
  List<Override> hostOverrides = const [],
}) async {
  await w.startShared(tester, hostOverrides: hostOverrides);
  w.now = DateTime(2026, 12, 11, 23, 5);
  expect(await w.rina!.ctl.finishNow(), CommitResult.saved);
  if (budiActive) await _bearer(w, budiToken, budiPin, active: true);
  await w.cycle(tester);
  await w.host.ctl.close();
  w.now = DateTime(2026, 12, 11, 23, 15);
}

/// Jalankan [f] sambil memajukan jam palsu per detik sampai selesai (≤ [limit]).
Future<T> _run<T>(WidgetTester tester, Future<T> f, {Duration limit = const Duration(seconds: 40)}) async {
  T? out;
  var done = false;
  f.then((v) {
    out = v;
    done = true;
  });
  for (var i = 0; i < limit.inSeconds && !done; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
  expect(done, isTrue, reason: 'serah selesai ≤ $limit');
  return out as T;
}

/// Jaringan HP host yang meneruskan ke relay tiruan tapi bisa menahan balasan GET (relay sudah memproses) atau
/// memperlambatnya.
class _Gate {
  final CoHostWorld w;
  _Gate(this.w);

  Completer<void>? hold;
  Duration getDelay = Duration.zero;

  late final relay = LiveRelay(
    base: Uri.parse('https://relay.test'),
    client: MockClient((req) async {
      final copy = http.Request(req.method, req.url)
        ..headers.addAll(req.headers)
        ..bodyBytes = req.bodyBytes;
      final res = await http.Response.fromStream(await w.fake.client.send(copy));
      if (req.method == 'GET') {
        if (getDelay > Duration.zero) await Future<void>.delayed(getDelay);
        final h = hold;
        if (h != null) await h.future;
      }
      return res;
    }),
  );

  List<Override> get overrides => [liveRelayProvider.overrideWithValue(relay)];
}

// ---- sisi HP co-host yang ditunjuk (22.8a langkah 0–6, CH-13) --------------------------------------------------------

/// IndexedDB satu browser: tiap box memuat salinan utuh saat dibuka (Hive web, dba (c)). Tiap tulisan tercatat
/// ([log]) supaya urutan dan isi klaim terbukti. [freezeAfter] = putus: setelah n tulisan berhasil, tulisan berikutnya
/// tidak pernah selesai (tab tertutup / baterai habis). [failAt] = tulisan ke-n gagal (kuota), sesudahnya normal.
class _Idb {
  final data = <String, String>{};
  final log = <String>[];
  int writes = 0;
  int? freezeAfter;
  int? failAt;
  _Box open() => _Box(this);
}

class _Box implements Box<String> {
  final _Idb idb;
  final Map<String, String> _cache;
  _Box(this.idb) : _cache = Map.of(idb.data);

  @override
  String? get(dynamic key, {String? defaultValue}) => _cache[key] ?? defaultValue;

  Future<void> _write(String op, String key, void Function() apply) {
    if (idb.freezeAfter != null && idb.writes >= idb.freezeAfter!) return Completer<void>().future;
    idb.writes++;
    if (idb.failAt == idb.writes) return Future.error(Exception('kuota penuh'));
    idb.log.add('$op $key');
    apply();
    return Future.value();
  }

  @override
  Future<void> put(dynamic key, String value) => _write('put', key as String, () {
    _cache[key] = value;
    idb.data[key] = value;
  });

  @override
  Future<void> delete(dynamic key) => _write('delete', key as String, () {
    _cache.remove(key);
    idb.data.remove(key);
  });

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    idb.log.add('${invocation.memberName}');
    return super.noSuchMethod(invocation);
  }
}

enum _ClaimNet {
  normal,

  /// R17 tidak sampai, lalu sinyal hilang (GET sesudahnya juga gagal).
  lost,

  /// R17 sampai di relay, balasannya hilang.
  dropResponse,

  /// Relay menjawab R17 `400` (SEC-4).
  badRequest,

  /// R17 tertahan di jaringan sampai [_CoNet.release] (melewati batas tunggu 10 detik), lalu baru sampai di relay.
  slow,
}

/// Jaringan HP co-host di atas relay tiruan, dengan gangguan khusus R17.
class _CoNet {
  final CoHostWorld w;
  _CoNet(this.w);

  bool offline = false;
  _ClaimNet claim = _ClaimNet.normal;
  final release = Completer<void>();
  final requests = <String>[];

  late final relay = LiveRelay(
    base: Uri.parse('https://relay.test'),
    client: MockClient((req) async {
      if (offline) throw http.ClientException('tidak ada internet');
      final isClaim = req.url.path.endsWith('/handover/claim');
      requests.add('${req.method} ${req.url.path}');
      if (isClaim && claim == _ClaimNet.lost) {
        offline = true;
        throw http.ClientException('putus');
      }
      if (isClaim && claim == _ClaimNet.badRequest) return http.Response('', 400);
      if (isClaim && claim == _ClaimNet.slow) await release.future;
      final copy = http.Request(req.method, req.url)
        ..headers.addAll(req.headers)
        ..bodyBytes = req.bodyBytes;
      final res = await http.Response.fromStream(await w.fake.client.send(copy));
      if (isClaim && claim == _ClaimNet.dropResponse) throw http.ClientException('balasan hilang');
      return res;
    }),
  );
}

/// HP co-host dengan `CoHostStore` di atas [_Idb] (seperti `main()` mode co-host + `MabarApp`).
class _Designated {
  final Phone phone;
  final _Idb idb;
  final CoHostStore store;
  final MemoryTabSession tab;
  final _CoNet net;
  int persists = 0;
  _Designated(this.phone, this.idb, this.store, this.tab, this.net);

  ProviderContainer get c => phone.c;
  HandoverController get handover => c.read(handoverProvider.notifier);
  LiveSession? get hiveLive => LiveSession.fromJson(idb.data['live']);
  ActiveTournament? get hiveActive => TournamentCodec.decode(idb.data['active']);
}

Future<_Designated> _joinDesignated(
  CoHostWorld w,
  String token,
  String pin,
  _Idb idb, {
  bool privateMode = false,
}) async {
  final net = _CoNet(w);
  final store = CoHostStore(privateMode ? null : idb.open(), open: () async => idb.open());
  final tab = MemoryTabSession();
  late final _Designated d;
  final p = await w.join(
    token,
    pin,
    overrides: [
      ...coHostModeOverrides((code: garudaCode, token: token), store),
      tabSessionProvider.overrideWithValue(tab),
      liveRelayProvider.overrideWithValue(net.relay),
      persistStorageProvider.overrideWithValue(() => d.persists++),
    ],
  );
  p.c.listen(liveHostProvider, (_, __) {});
  tab.write(garudaCode, t: token, s: p.sync.coHostCredential!.session);
  return d = _Designated(p, idb, store, tab, net);
}

/// 19O dengan HP Rina ber-`CoHostStore`: v84 diakhiri, Selesai di HP Andi (slot terakhir), Rina & Budi co-host.
Future<_Designated> _v84Rina(CoHostWorld w, WidgetTester tester, _Idb idb, {bool privateMode = false}) async {
  await w.startGaruda();
  await w.invite(rinaToken, rinaPin);
  await w.invite(budiToken, budiPin);
  final rina = await _joinDesignated(w, rinaToken, rinaPin, idb, privateMode: privateMode);
  w.rina = rina.phone;
  w.budi = await w.join(budiToken, budiPin);
  await w.settle(tester);
  w.now = DateTime(2026, 12, 11, 23, 5);
  expect(await rina.phone.ctl.finishNow(), CommitResult.saved);
  await w.cycle(tester);
  await w.host.ctl.close();
  w.now = DateTime(2026, 12, 11, 23, 15);
  return rina;
}

/// Turnamen milik HP Rina sendiri (mode sendiri, tab app biasa): [finished] = sudah diakhiri.
String _rinaOwn({required bool finished}) {
  final c = ProviderContainer(overrides: [clockProvider.overrideWithValue(() => DateTime(2026, 12, 4, 19))]);
  final ctl = c.read(tournamentProvider.notifier)..startIfNeeded(garudaConfig());
  if (finished) ctl.finishNow();
  final raw = TournamentCodec.encode(c.read(tournamentProvider)!);
  c.dispose();
  return raw;
}

String _idOf(String raw) => TournamentCodec.decode(raw)!.tournament.id;

/// Simpanan Rina sebelum klaim: turnamen sendiri yang sudah diakhiri di slot aktif + turnamen terakhir lama.
_Idb _rinaIdb() => _Idb()
  ..data['active'] = _rinaOwn(finished: true)
  ..data['lastFinished'] = _rinaOwn(finished: true);

/// Amplop terbaru di relay (GET tanpa header, seperti sync).
Future<LiveEnvelope> _envelope(CoHostWorld w) async =>
    (await w.setup.fetchShared(garudaCode, since: 0, meta: 0)).envelope!;

void main() {
  late CoHostWorld w;
  setUp(() => w = CoHostWorld());

  testWidgets('AC-CH25 19O: serah ke Co-host 1 → pelepasan di HP Andi, rev tetap, Budi tetap co-host', (tester) async {
    await _v84(w, tester);
    final andiToken = w.host.session!.token;
    final v84 = w.rev;
    final rows = _handover(w).rows()!;
    expect(rows, [const HandoverRow(slot: 1, id: '4HTW'), const HandoverRow(slot: 2, id: '9KQP')]);

    final f = _handover(w).handOver(1);
    await w.settle(tester);
    expect(_handover(w).state, 1, reason: '"Menyerahkan…"');
    expect(w.fake.state(garudaCode)!.handover?.slot, 1);
    // 23.15 + 6 detik: HP Rina mengklaim (simpan dulu, lalu R17).
    await w.settle(tester, const Duration(seconds: 6));
    final rina = await _bearer(w, rinaToken, rinaPin);
    final claim = await w.setup.claim(garudaCode, rina, ifMatch: v84, tokenHash: sha256Hex(_h));
    expect(claim, isA<LiveOk<({int rev, int meta, String hostKey})>>());

    expect(await _run(tester, f), HandoverResult.handedOver);
    expect(_handover(w).state, isNull);
    expect(w.host.session, isNull);
    expect(w.host.store.loadLive(), isNull);
    expect(w.host.c.read(lastFinishedProvider), isNull);
    expect(w.host.store.loadLastFinished(), isNull, reason: 'Hive Andi tanpa turnamen itu');
    expect(w.host.c.read(handedOverNoticeProvider)!.slot, 1, reason: '"Diserahkan ke Co-host 1"');
    expect(w.host.store.loadLiveTrash(), isEmpty, reason: 'live yang diserahkan tidak masuk liveTrash');
    expect(w.fake.log.where((l) => l == 'DELETE K7M2QX'), isEmpty, reason: 'tanpa R12');
    expect(w.rev, v84, reason: 'serah tidak mengubah turnamen');
    expect(w.fake.state(garudaCode)!.cohosts.map((c) => c.slot), [2]);

    // Budi tetap menulis dengan sesi lama; token Andi ditolak.
    await w.cycle(tester);
    expect(w.budi!.view!.status, SyncStatus.live);
    expect(await w.budi!.ctl.resume({'c1': 60}), CommitResult.saved);
    final andi = await w.setup.handOver(garudaCode, andiToken, 2);
    expect((andi as LiveRefused).reason, LiveRefusal.forbidden);
    w.dispose();
  });

  testWidgets('AC-CH25 pelepasan saat ambil berkala (kait sync) sebelum serah melihatnya', (tester) async {
    await _v84(w, tester, budiActive: false);
    final f = _handover(w).handOver(1);
    await w.settle(tester);
    final rina = await _bearer(w, rinaToken, rinaPin);
    await w.setup.claim(garudaCode, rina, ifMatch: w.rev, tokenHash: sha256Hex(_h));
    // Ambil berkala 10 detik melihat `hostKey` lain lebih dulu daripada ambil 3 detik? Keduanya boleh: satu pelepasan.
    expect(await _run(tester, f), HandoverResult.handedOver);
    await w.cycle(tester);
    expect(w.host.session, isNull);
    expect(w.host.c.read(handedOverNoticeProvider)!.slot, 1);
    w.dispose();
  });

  group('AC-CH28', () {
    testWidgets(
      '19P: baris Budi mati "Ada turnamen aktif"; Rina tidak mengambil → 20 dtk + GET terakhir → tidak terhubung',
      (tester) async {
        await _v84(w, tester, budiActive: true);
        final rows = _handover(w).rows()!;
        expect(rows, [
          const HandoverRow(slot: 1, id: '4HTW'),
          const HandoverRow(slot: 2, id: '9KQP', disabledReason: HandoverRules.activeReason),
        ]);
        final last = w.host.c.read(lastFinishedProvider);
        final rev = w.rev;
        final f = _handover(w).handOver(1);
        await w.settle(tester, const Duration(seconds: 19));
        expect(_handover(w).state, 1, reason: 'belum 20 detik');
        expect(await _run(tester, f), HandoverResult.notConnected);
        expect(identical(w.host.c.read(lastFinishedProvider), last), isTrue);
        expect(w.host.session!.coHosts.length, 2);
        expect(w.host.store.loadLastFinished(), isNotNull);
        expect(w.rev, rev);
        expect(w.host.c.read(handedOverNoticeProvider), isNull);
        w.dispose();
      },
    );

    testWidgets('R16 409 active (Budi membuat turnamen setelah dialog dibuka) → active, tidak berubah', (tester) async {
      await _v84(w, tester);
      expect(_handover(w).rows()!.every((r) => r.enabled), isTrue, reason: 'dialog dibuka sebelum Budi membuat');
      await _bearer(w, budiToken, budiPin, active: true);
      expect(await _handover(w).handOver(2), HandoverResult.active);
      expect(w.host.session!.coHosts.length, 2);
      w.dispose();
    });

    testWidgets('declined active / invalid dari HP ditunjuk (R18) → toast sesuai, tidak berubah', (tester) async {
      await _v84(w, tester);
      final rina = await _bearer(w, rinaToken, rinaPin);
      for (final (reason, expected) in [('active', HandoverResult.active), ('invalid', HandoverResult.invalid)]) {
        final f = _handover(w).handOver(1);
        await w.settle(tester);
        expect(await w.setup.decline(garudaCode, rina, reason: reason), isA<LiveOk<void>>());
        expect(await _run(tester, f), expected);
        expect(w.host.c.read(lastFinishedProvider), isNotNull);
        // `active` menandai Rina punya turnamen; kembalikan untuk putaran berikutnya.
        await _bearer(w, rinaToken, rinaPin);
      }
      w.dispose();
    });

    testWidgets('putus: klaim sampai, HP Andi offline saat GET terakhir → tidak ada internet; online → pelepasan', (
      tester,
    ) async {
      await _v84(w, tester);
      final f = _handover(w).handOver(1);
      await w.settle(tester);
      w.host.net.mode = NetMode.offline;
      final rina = await _bearer(w, rinaToken, rinaPin);
      await w.setup.claim(garudaCode, rina, ifMatch: w.rev, tokenHash: sha256Hex(_h));
      expect(await _run(tester, f), HandoverResult.offline);
      expect(w.host.c.read(lastFinishedProvider), isNotNull, reason: 'belum tahu: turnamen tetap');
      expect(w.host.session, isNotNull);

      w.host.net.mode = NetMode.online;
      await w.cycle(tester);
      expect(w.host.session, isNull);
      expect(w.host.c.read(lastFinishedProvider), isNull);
      expect(w.host.c.read(handedOverNoticeProvider)!.slot, 1);
      expect(w.fake.lives.containsKey(garudaCode), isTrue, reason: 'tanpa R12');
      w.dispose();
    });

    testWidgets('kedaluwarsa: Rina klaim setelah until → 410; Andi tetap host', (tester) async {
      await _v84(w, tester);
      final f = _handover(w).handOver(1);
      expect(await _run(tester, f), HandoverResult.notConnected);
      w.now = w.now.add(const Duration(seconds: 21));
      final rina = await _bearer(w, rinaToken, rinaPin);
      final claim = await w.setup.claim(garudaCode, rina, ifMatch: w.rev, tokenHash: sha256Hex(_h));
      expect((claim as LiveRefused).reason, LiveRefusal.expired);
      await w.cycle(tester);
      expect(w.host.session, isNotNull);
      expect(w.host.c.read(lastFinishedProvider), isNotNull);
      w.dispose();
    });

    testWidgets('R16 tanpa internet → offline; 409 lain (Budi keluar) → stale + baris diperbarui', (tester) async {
      await _v84(w, tester);
      w.host.net.mode = NetMode.offline;
      expect(await _handover(w).handOver(1), HandoverResult.offline);
      w.host.net.mode = NetMode.online;
      final budi = await _bearer(w, budiToken, budiPin);
      await w.setup.leave(garudaCode, budi);
      expect(_handover(w).rows()!.map((r) => r.slot), [1, 2], reason: 'amplop dialog basi');
      expect(await _handover(w).handOver(2), HandoverResult.stale);
      expect(_handover(w).rows()!.map((r) => r.slot), [1]);
      expect(w.host.session!.coHosts.map((c) => c.slot), [1]);
      w.dispose();
    });
  });

  group('AC-CH29', () {
    testWidgets('tanpa co-host → null (dialog 3.10)', (tester) async {
      await w.startGaruda();
      expect(_handover(w).rows(), isNull);
      w.dispose();
    });

    testWidgets('offline / belum pernah ambil sejak app dibuka → kosong (19Q)', (tester) async {
      await w.startShared(tester);
      await w.cycle(tester);
      expect(_handover(w).rows(), isNotEmpty);
      w.host.net.mode = NetMode.offline;
      await w.cycle(tester);
      await w.cycle(tester);
      expect(w.host.view!.offline, isTrue);
      expect(_handover(w).rows(), isEmpty);
      // App dibuka ulang tanpa internet: belum pernah berhasil mengambil.
      final store = w.host.store;
      w.drop(w.host);
      w.openHost(store: store, net: NetMode.offline);
      await w.settle(tester);
      expect(_handover(w).rows(), isEmpty);
      w.dispose();
    });

    testWidgets('semua "Link mati", belum masuk, atau "Versi app beda" → kosong', (tester) async {
      await w.startShared(tester, budiVersion: '3.12.0');
      final st = w.fake.state(garudaCode)!;
      st.cohosts.first.dead = true;
      st.meta++;
      await w.cycle(tester);
      final rows = _handover(w).rows();
      expect(rows, isEmpty, reason: 'Rina mati (tidak tampil), Budi versi beda (mati) → nol bisa dipilih');
      st.cohosts.last
        ..ready = false
        ..app = null;
      st.meta++;
      await w.cycle(tester);
      expect(_handover(w).rows(), isEmpty);
      w.dispose();
    });
  });

  group('pelepasan 22.8a', () {
    testWidgets('idempoten: kait dipanggil berulang → satu pelepasan, sesi null dulu (tanpa R12)', (tester) async {
      await w.startShared(tester, withBudi: false);
      final id = w.host.active!.tournament.id;
      final s = w.host.session!;
      w.fake.state(garudaCode)!
        ..tokenHash = sha256Hex(_h)
        ..meta += 1;
      await w.cycle(tester);
      expect(w.host.session, isNull);
      expect(w.host.active, isNull);
      expect(w.host.store.loadActive(), isNull);
      final notice = w.host.c.read(handedOverNoticeProvider);
      expect(notice, isNotNull);
      // Kait/serah yang datang belakangan: tidak ada pelepasan kedua.
      await _handover(w).releaseHandedOver(1);
      await w.cycle(tester);
      expect(identical(w.host.c.read(handedOverNoticeProvider), notice), isTrue, reason: 'satu toast');
      expect(w.fake.log.where((l) => l == 'DELETE K7M2QX'), isEmpty);
      expect(w.host.store.loadLiveTrash(), isEmpty);
      expect(s.tournamentId, id);
      w.dispose();
    });

    testWidgets('gen lain atau sesi tanpa gen → tidak melepas (I-CH9)', (tester) async {
      await w.startShared(tester, withBudi: false);
      final s = w.host.session!;
      final env = LiveEnvelope(
        rev: w.rev,
        payload: w.relayPayload,
        meta: 9,
        gen: '0123456789abcdef',
        cohosts: const [],
        hostApp: appVersion,
        hostKey: sha256Hex(_h).substring(0, 8),
        by: 0,
        at: 0,
        handover: null,
        handed: 1,
        declined: null,
      );
      expect(await _handover(w).releaseFromEnvelope(env), isFalse);
      w.host.c
          .read(liveSessionProvider.notifier)
          .set(LiveSession(tournamentId: s.tournamentId, code: s.code, token: s.token, coHosts: s.coHosts));
      final same = LiveEnvelope(
        rev: env.rev,
        payload: env.payload,
        meta: env.meta,
        gen: s.gen,
        cohosts: const [],
        hostApp: appVersion,
        hostKey: env.hostKey,
        by: 0,
        at: 0,
        handover: null,
        handed: 1,
        declined: null,
      );
      expect(await _handover(w).releaseFromEnvelope(same), isFalse, reason: 'sesi tanpa gen');
      expect(w.host.active, isNotNull);
      expect(TournamentCodec.encode(w.host.active!), isNotEmpty);
      w.dispose();
    });
  });

  group('keputusan review CH-6', () {
    testWidgets('sync melepas duluan saat ambil serah berjalan → handedOver, bukan gone', (tester) async {
      final gate = _Gate(w);
      await _v84(w, tester, hostOverrides: gate.overrides);
      final f = _handover(w).handOver(1);
      await w.settle(tester);
      final rina = await _bearer(w, rinaToken, rinaPin);
      await w.setup.claim(garudaCode, rina, ifMatch: w.rev, tokenHash: sha256Hex(_h));
      // Ambil serah (3 dtk) sudah melihat `hostKey` lain, balasannya tertahan; kait sync melepas lebih dulu.
      gate.hold = Completer<void>();
      await w.settle(tester, HandoverController.pollInterval);
      await _handover(w).releaseHandedOver(1);
      gate.hold!.complete();
      gate.hold = null;
      expect(await _run(tester, f), HandoverResult.handedOver);
      expect(w.host.session, isNull);
      w.dispose();
    });

    testWidgets('jaringan lambat: batas 20 dtk dari jam sejak 202 (termasuk lama ambil), lalu GET terakhir', (
      tester,
    ) async {
      final gate = _Gate(w);
      await _v84(w, tester, hostOverrides: gate.overrides);
      gate.getDelay = const Duration(milliseconds: 2900);
      HandoverResult? out;
      _handover(w).handOver(1).then((r) => out = r);
      var seconds = 0;
      while (out == null && seconds < 60) {
        await tester.pump(const Duration(seconds: 1));
        seconds++;
      }
      expect(out, HandoverResult.notConnected);
      // 20 dtk + GET terakhir 2,9 dtk; menghitung jeda saja = ±38 dtk.
      expect(seconds, inInclusiveRange(21, 24));
      gate.getDelay = Duration.zero;
      await w.settle(tester, const Duration(seconds: 10));
      w.dispose();
    });

    testWidgets('serah saat serah lain berjalan → busy, tanpa R16 kedua', (tester) async {
      await _v84(w, tester);
      final f = _handover(w).handOver(1);
      await w.settle(tester);
      expect(await _handover(w).handOver(2), HandoverResult.busy);
      expect(w.fake.log.where((l) => l == 'POST K7M2QX handover').length, 1);
      expect(await _run(tester, f), HandoverResult.notConnected);
      w.dispose();
    });
  });

  group('sisi Rina (CH-13)', () {
    const claimLog = 'POST K7M2QX handover claim';
    int claims() => w.fake.log.where((l) => l == claimLog).length;

    testWidgets('AC-CH25 19O: Rina klaim → Hive Rina active = v84, live token baru tanpa claim, promosi di tempat', (
      tester,
    ) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      expect(idb.log, isEmpty, reason: 'nol tulisan sebelum klaim (AC-CH3)');
      final v84 = w.rev;
      final v84Id = w.host.c.read(lastFinishedProvider)!.tournament.id;

      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.handedOver);
      await w.settle(tester);
      // Urutan tulis 22.8a langkah 4–5 di browser yang belum punya turnamen (tanpa 4.2).
      expect(idb.log.take(5), ['put claimUndo', 'put live', 'put active', 'put live', 'delete claimUndo']);
      expect(idb.data.containsKey('claimUndo'), isFalse);
      expect(rina.hiveActive!.tournament.id, v84Id);
      expect(rina.hiveActive!.tournament.isFinished, isTrue);
      final live = rina.hiveLive!;
      expect(live.claim, isFalse);
      expect(live.promoted, isTrue, reason: 'keputusan 182');
      expect(live.code, garudaCode);
      expect(live.token, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(sha256Hex(live.token).substring(0, 8), w.fake.state(garudaCode)!.hostKey);
      expect(live.gen, w.fake.state(garudaCode)!.gen);
      expect(live.coHosts.map((c) => c.slot), [2]);

      // Promosi di tempat: tag "1 co-host", wewenang host, sesi tab dihapus, persist sekali, toast.
      expect(rina.c.read(coHostPromotedProvider), isTrue);
      expect(rina.c.read(capabilitiesProvider).role, AppRole.host);
      expect(rina.phone.view!.role, SyncRole.host);
      expect(rina.phone.session!.token, live.token);
      expect(rina.c.read(liveHostProvider)!.code, garudaCode);
      expect(rina.tab.read(garudaCode), isNull);
      expect(rina.persists, 1);
      expect(rina.c.read(claimedNoticeProvider), 1);
      expect(rina.phone.active!.tournament.id, v84Id, reason: 'tournamentProvider tidak di-invalidate');
      expect(w.rev, v84);
      expect(w.host.session, isNull);

      await w.cycle(tester);
      expect(rina.phone.view!.role, SyncRole.host);
      expect(rina.phone.view!.status, SyncStatus.live);
      expect(w.budi!.view!.status, SyncStatus.live);
      expect(w.rev, v84);
      w.dispose();
    });

    // Keputusan 182: penanda hasil serah tersimpan di `live`, jadi toast/tombol bertahan setelah WebView dimuat ulang
    // di alamat biasa (container baru dari simpanan yang sama, tanpa link co-host).
    testWidgets('keputusan 182 klaim sukses + muat ulang: "Buka di browser" tetap; turnamen aktif lain → tidak', (
      tester,
    ) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.handedOver);
      await w.settle(tester);
      expect(rina.c.read(openInBrowserProvider), isFalse, reason: 'UA Chrome biasa di test');
      w.drop(rina.phone);

      ProviderContainer reload(_Idb from) => ProviderContainer(
        overrides: [
          tournamentStoreProvider.overrideWithValue(TournamentStore(from.open())),
          inAppBrowserProvider.overrideWithValue(InAppBrowser.androidInstagram),
        ],
      );
      final again = reload(idb);
      addTearDown(again.dispose);
      expect(again.read(coHostPromotedProvider), isFalse, reason: 'provider memori tidak ikut');
      expect(again.read(openInBrowserProvider), isTrue);

      // Slot aktif berganti (turnamen lain) → penanda gugur bersama `tournamentId`.
      final other = _Idb()
        ..data.addAll(idb.data)
        ..data['active'] = _rinaOwn(finished: false);
      final elsewhere = reload(other);
      addTearDown(elsewhere.dispose);
      expect(elsewhere.read(openInBrowserProvider), isFalse);

      // Sesi live baru (bukan hasil serah) tidak membawa penanda.
      expect(
        LiveSession.fromJson(
          jsonEncode(const LiveSession(tournamentId: 't', code: 'K7M2QX', token: 'x').toJson()),
        )!.promoted,
        isFalse,
      );
      w.dispose();
    });

    // Tabel 22.8a langkah 6. Simpanan Rina: turnamen sendiri yang sudah diakhiri (aktif) + turnamen terakhir lama, jadi
    // tulisan klaim = 1 claimUndo, 2 lastFinished, 3 live{claim}, 4 active, R17, 5 live, 6 hapus claimUndo.
    for (final (point, freeze, net, onlineResult, offlineResult) in [
      ('4.1', 1, _ClaimNet.normal, ClaimBoot.restored, ClaimBoot.restored),
      ('4.2', 2, _ClaimNet.normal, ClaimBoot.restored, ClaimBoot.restored),
      ('4.3', 3, _ClaimNet.normal, ClaimBoot.restored, ClaimBoot.pending),
      ('4.4 (R17 tidak sampai)', null, _ClaimNet.lost, ClaimBoot.restored, ClaimBoot.pending),
      ('R17 200', 4, _ClaimNet.normal, ClaimBoot.finished, ClaimBoot.pending),
      ('R17 200, sebelum claimUndo dihapus', 5, _ClaimNet.normal, ClaimBoot.finished, ClaimBoot.finished),
    ]) {
      for (final online in [true, false]) {
        testWidgets('AC-CH25 putus (dba): putus setelah $point, boot ${online ? 'online' : 'offline'}', (tester) async {
          final idb = _rinaIdb();
          final original = Map.of(idb.data);
          final ownId = _idOf(original['active']!);
          final oldLastId = _idOf(original['lastFinished']!);
          final rina = await _v84Rina(w, tester, idb);
          final v84Id = w.host.c.read(lastFinishedProvider)!.tournament.id;
          idb.freezeAfter = freeze;
          rina.net.claim = net;
          await _run(tester, _handover(w).handOver(1));
          expect(claims(), freeze != null && freeze >= 4 ? 1 : 0, reason: 'simpan dulu, baru R17');

          // Tab tertutup di titik itu; boot ulang di atas IndexedDB yang sama, setelah `until` serah lewat (jam relay).
          w.drop(rina.phone);
          idb.freezeAfter = null;
          w.now = w.now.add(const Duration(seconds: 21));
          var persists = 0;
          final relay = (Net(w.fake)..mode = online ? NetMode.online : NetMode.offline).relay;
          final boot = await finishInterruptedClaim(TournamentStore(idb.open()), relay, persist: () => persists++);
          final store = boot.store;
          final result = online ? onlineResult : offlineResult;
          expect(boot.pending != null, result == ClaimBoot.pending, reason: 'baca saja hanya saat tertunda');
          switch (result) {
            case ClaimBoot.restored:
              expect(idb.data, original, reason: 'dipulihkan mentah dari claimUndo');
              expect(store.loadLastFinished()!.tournament.id, oldLastId, reason: 'turnamen terakhir lama kembali');
              expect(hostsLive(store, garudaCode), isFalse);
              expect(persists, 0);
            case ClaimBoot.pending:
              expect(idb.data.containsKey('claimUndo'), isTrue, reason: 'Hive dibiarkan sampai GET berhasil');
              expect(store.loadActive()!.tournament.id, ownId, reason: 'turnamen hasil klaim tidak tampil');
              expect(store.loadLastFinished()!.tournament.id, oldLastId);
              expect(store.loadLive(), isNull);
              expect(hostsLive(store, garudaCode), isFalse);
            case ClaimBoot.finished:
              expect(idb.data.containsKey('claimUndo'), isFalse);
              expect(LiveSession.fromJson(idb.data['live'])!.claim, isFalse);
              expect(store.loadActive()!.tournament.id, v84Id);
              expect(store.loadLastFinished()!.tournament.id, ownId, reason: 'turnamen diakhiri Rina menggantikan');
              expect(hostsLive(store, garudaCode), isTrue, reason: 'hostsLive dicek ulang → boot host');
              expect(persists, 1);
            case ClaimBoot.none:
              fail('bukan hasil tabel');
          }
          w.dispose();
        });
      }
    }

    testWidgets('AC-CH26 setelah 19O: Rina Lanjutkan → Undang slot 1 PIN 6047; token Andi 403; Cabut Budi; Hentikan', (
      tester,
    ) async {
      final rina = await _v84Rina(w, tester, _Idb());
      final andiToken = w.host.session!.token;
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.handedOver);
      await w.settle(tester);
      final v84 = w.rev;
      w.now = DateTime(2026, 12, 12, 10);
      expect(await rina.phone.ctl.resume({'c1': 60}), CommitResult.saved);
      expect(w.rev, v84 + 1);

      w.fake.nextInvites.add((token: 'R7NA2B3C4D5E6F7G8H9J', pin: nextPins[1]));
      final live = rina.c.read(liveHostProvider.notifier);
      final inv = await live.inviteCoHost();
      expect(inv.status, CoHostInviteStatus.invited);
      expect(inv.invite!.slot, 1);
      expect(inv.invite!.pin, '6047');
      expect(rina.phone.session!.coHosts.map((c) => c.slot), [1, 2]);

      // Token Andi: R5, R6, R9–R12, R16 ditolak.
      final payload = w.relayPayload;
      final forbidden = isA<LiveRelayException>().having((e) => e.status, 'status', 403);
      await expectLater(w.setup.push(garudaCode, andiToken, payload), throwsA(forbidden));
      expect(
        (await w.setup.write(garudaCode, andiToken, payload, ifMatch: w.rev) as LiveRefused).reason,
        LiveRefusal.forbidden,
      );
      expect((await w.setup.invite(garudaCode, andiToken) as LiveRefused).reason, LiveRefusal.forbidden);
      expect((await w.setup.revoke(garudaCode, andiToken, 2) as LiveRefused).reason, LiveRefusal.forbidden);
      expect((await w.setup.revokeAll(garudaCode, andiToken) as LiveRefused).reason, LiveRefusal.forbidden);
      await expectLater(w.setup.delete(garudaCode, andiToken), throwsA(forbidden));
      expect((await w.setup.handOver(garudaCode, andiToken, 2) as LiveRefused).reason, LiveRefusal.forbidden);

      expect(await live.revokeCoHost(2), CoHostRevokeStatus.done);
      expect(rina.phone.session!.coHosts.map((c) => c.slot), [1]);
      await w.cycle(tester);
      expect(w.budi!.view!.status, SyncStatus.revoked);

      expect(await live.stop(), isTrue);
      expect(rina.phone.session, isNull);
      expect(w.fake.lives.containsKey(garudaCode), isFalse);
      w.dispose();
    });

    testWidgets('AC-CH27 setelah 19O: alamat biasa offline → turnamen dari Hive Rina; link lama → boot host; Cabut '
        'semua offline → takeover', (tester) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.handedOver);
      await w.settle(tester);
      final v84Id = rina.hiveActive!.tournament.id;
      w.drop(rina.phone);

      final offline = (Net(w.fake)..mode = NetMode.offline).relay;
      final store = (await finishInterruptedClaim(TournamentStore(idb.open()), offline, persist: () {})).store;
      expect(hostsLive(store, garudaCode), isTrue, reason: 'link co-host lama → boot host tanpa layar PIN (U-CH25)');
      final again = w.openHost(store: store, net: NetMode.offline);
      expect(again.active!.tournament.id, v84Id);
      expect(again.active!.tournament.isFinished, isTrue);
      expect(again.session!.code, garudaCode);
      expect(again.c.read(capabilitiesProvider).role, AppRole.host);

      again.c.read(liveHostProvider.notifier).revokeAllOffline();
      expect(again.session!.coHosts, isEmpty);
      expect(LiveSession.fromJson(idb.data['live'])!.coHosts, isEmpty);
      again.net.mode = NetMode.online;
      await w.settle(tester, LiveHostController.retryDelay);
      expect(w.fake.state(garudaCode)!.cohosts, isEmpty, reason: 'R5 = takeover, co-host dicabut');
      await w.cycle(tester);
      expect(w.budi!.view!.status, SyncStatus.revoked);
      w.dispose();
    });

    testWidgets('AC-CH28 dua-tab (dba) + varian: tab app biasa memulai turnamen setelah dialog dibuka → reopen → R18 '
        'active, Hive tidak tersentuh', (tester) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      expect(_handover(w).rows()!.every((r) => r.enabled), isTrue);
      // Tab app biasa lain di browser Rina menulis ke IndexedDB; box tab co-host tidak melihatnya tanpa reopen.
      final own = _rinaOwn(finished: false);
      idb.data['active'] = own;
      expect(rina.store.ownHasRunning(), isFalse, reason: 'snapshot box tab co-host basi');
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.active);
      expect(idb.log, isEmpty);
      expect(idb.data, {'active': own});
      expect(claims(), 0);
      expect(rina.c.read(coHostPromotedProvider), isFalse);
      expect(w.host.session, isNotNull);
      expect(w.host.c.read(lastFinishedProvider), isNotNull);
      w.dispose();
    });

    testWidgets('AC-CH28 privat (dba): CoHostStore di atas memori (canPromote false) → noStorage + R18 invalid, nol '
        'tulisan', (tester) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb, privateMode: true);
      expect(rina.store.canPromote, isFalse);
      expect(await w.setup.handOver(garudaCode, w.host.session!.token, 1), isA<LiveOk<int>>());
      expect(await rina.handover.claim(await _envelope(w), 1), ClaimResult.noStorage);
      expect(w.fake.state(garudaCode)!.declined, (slot: 1, reason: 'invalid'));
      expect(idb.log, isEmpty);
      expect(idb.data, isEmpty);
      expect(claims(), 0);
      expect(rina.c.read(coHostPromotedProvider), isFalse);
      // Lewat serah HP Andi: "tidak bisa menerima · belum diserahkan".
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.invalid);
      expect(w.host.c.read(lastFinishedProvider), isNotNull);
      w.dispose();
    });

    testWidgets('AC-CH28 putus: balasan R17 hilang, Andi offline saat GET terakhir → Rina GET → host; Andi online → '
        'pelepasan', (tester) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      rina.net.claim = _ClaimNet.dropResponse;
      final f = _handover(w).handOver(1);
      await w.settle(tester);
      w.host.net.mode = NetMode.offline;
      expect(await _run(tester, f), HandoverResult.offline);
      expect(claims(), 1, reason: 'tidak klaim ulang membabi buta');
      expect(rina.c.read(coHostPromotedProvider), isTrue);
      expect(rina.hiveLive!.claim, isFalse);
      expect(idb.data.containsKey('claimUndo'), isFalse);
      expect(sha256Hex(rina.hiveLive!.token).substring(0, 8), w.fake.state(garudaCode)!.hostKey);
      expect(w.host.session, isNotNull, reason: 'Andi belum tahu');

      w.host.net.mode = NetMode.online;
      await w.cycle(tester);
      expect(w.host.session, isNull);
      expect(w.host.c.read(handedOverNoticeProvider)!.slot, 1);
      w.dispose();
    });

    testWidgets('AC-CH28 kedaluwarsa: Rina klaim setelah until → 410 → Hive Rina dipulihkan; Andi tetap host', (
      tester,
    ) async {
      final idb = _rinaIdb();
      final original = Map.of(idb.data);
      final rina = await _v84Rina(w, tester, idb);
      expect(await w.setup.handOver(garudaCode, w.host.session!.token, 1), isA<LiveOk<int>>());
      final env = await _envelope(w);
      expect(env.handover, 1);
      w.now = w.now.add(const Duration(seconds: 21));
      expect(await rina.handover.claim(env, 1), ClaimResult.refused);
      expect(claims(), 1);
      expect(idb.data, original);
      expect(idb.log, [
        'put claimUndo',
        'put lastFinished',
        'put live',
        'put active',
        'put active',
        'put lastFinished',
        'delete live',
        'delete claimUndo',
      ]);
      expect(rina.c.read(coHostPromotedProvider), isFalse);
      await w.cycle(tester);
      expect(w.host.session, isNotNull);
      expect(w.host.c.read(lastFinishedProvider), isNotNull);
      w.dispose();
    });

    testWidgets('AC-CH30 (klien): co-host tidak memulai serah; Budi tidak mengklaim serah ke slot 1, R17 paksa → 410', (
      tester,
    ) async {
      await w.startGaruda();
      await w.invite(rinaToken, rinaPin);
      await w.invite(budiToken, budiPin);
      final rina = await _joinDesignated(w, rinaToken, rinaPin, _Idb());
      final budiIdb = _Idb();
      final budi = await _joinDesignated(w, budiToken, budiPin, budiIdb);
      await w.settle(tester);
      expect(await rina.handover.handOver(2), HandoverResult.gone, reason: 'co-host tanpa sesi host');
      expect(w.fake.log.where((l) => l == 'POST K7M2QX handover'), isEmpty);

      expect(await w.setup.handOver(garudaCode, w.host.session!.token, 1), isA<LiveOk<int>>());
      final env = await _envelope(w);
      await w.cycle(tester);
      expect(budi.net.requests.where((r) => r.endsWith('/handover/claim')), isEmpty);
      expect(budiIdb.log, isEmpty);
      expect(rina.c.read(coHostPromotedProvider), isTrue);

      expect(await budi.handover.claim(env, 2), ClaimResult.refused);
      expect(budiIdb.data, isEmpty, reason: 'dipulihkan');
      expect(budi.c.read(coHostPromotedProvider), isFalse);
      w.dispose();
    });

    testWidgets('SEC-4 (klien menerima 400): dipulihkan, serah tetap tertunda, tokenHash relay tidak berubah', (
      tester,
    ) async {
      final idb = _rinaIdb();
      final original = Map.of(idb.data);
      final rina = await _v84Rina(w, tester, idb);
      rina.net.claim = _ClaimNet.badRequest;
      expect(await w.setup.handOver(garudaCode, w.host.session!.token, 1), isA<LiveOk<int>>());
      final hash = w.fake.state(garudaCode)!.tokenHash;
      expect(await rina.handover.claim(await _envelope(w), 1), ClaimResult.refused);
      expect(idb.data, original);
      expect(w.fake.state(garudaCode)!.tokenHash, hash);
      expect(w.fake.state(garudaCode)!.handover?.slot, 1);
      expect(rina.c.read(coHostPromotedProvider), isFalse);
      w.dispose();
    });

    testWidgets('412: Budi menyimpan v85 setelah serah dimulai → pulihkan, klaim lagi dengan payload terbaru', (
      tester,
    ) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      expect(await w.setup.handOver(garudaCode, w.host.session!.token, 1), isA<LiveOk<int>>());
      final env = await _envelope(w);
      expect(await w.budi!.ctl.resume({'c1': 60}), CommitResult.saved);
      final latest = TournamentCodec.decode(w.relayPayload)!;
      expect(await rina.handover.claim(env, 1), ClaimResult.claimed);
      expect(claims(), 2);
      expect(TournamentCodec.encode(rina.hiveActive!), TournamentCodec.encode(latest));
      expect(idb.log.take(12), [
        'put claimUndo',
        'put live',
        'put active',
        'delete active',
        'delete lastFinished',
        'delete live',
        'delete claimUndo',
        'put claimUndo',
        'put live',
        'put active',
        'put live',
        'delete claimUndo',
      ]);
      expect(rina.c.read(coHostPromotedProvider), isTrue);
      await w.settle(tester);
      w.dispose();
    });

    testWidgets('tulisan gagal (kuota) di 4.3 → pulihkan dari claimUndo, R18 invalid, tanpa R17', (tester) async {
      final idb = _rinaIdb();
      final original = Map.of(idb.data);
      final rina = await _v84Rina(w, tester, idb);
      idb.failAt = 3;
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.invalid);
      expect(idb.data, original);
      expect(idb.log, [
        'put claimUndo',
        'put lastFinished',
        'put active',
        'put lastFinished',
        'delete live',
        'delete claimUndo',
      ]);
      expect(claims(), 0);
      expect(rina.c.read(coHostPromotedProvider), isFalse);
      w.dispose();
    });

    testWidgets('sesi claim: true diabaikan LiveHostController dan HandoverController sampai klaim selesai', (
      tester,
    ) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      // Putus setelah 4.3 (browser kosong: claimUndo, live{claim}; active belum).
      idb.freezeAfter = 2;
      final f = _handover(w).handOver(1);
      await w.settle(tester, SharedSyncController.interval);
      expect(idb.log, ['put claimUndo', 'put live']);
      expect(rina.hiveLive!.claim, isTrue);
      expect(rina.phone.session, isNull);
      expect(rina.c.read(liveHostProvider), isNull);
      expect(rina.handover.rows(), isNull);
      expect(rina.c.read(coHostPromotedProvider), isFalse);
      expect(rina.phone.view!.role, SyncRole.coHost);
      expect(await _run(tester, f), HandoverResult.notConnected);

      // App biasa di atas Hive yang sama tanpa boot: sesi claim tidak dimuat, tidak ada kiriman.
      final puts = w.fake.log.where((l) => l.startsWith('PUT')).length;
      final plain = w.openHost(store: TournamentStore(idb.open()));
      await w.settle(tester);
      expect(plain.c.read(liveHostProvider), isNull);
      expect(plain.c.read(handoverProvider.notifier).rows(), isNull);
      expect(w.fake.log.where((l) => l.startsWith('PUT')).length, puts);
      w.dispose();
    });

    for (final arrives in [true, false]) {
      testWidgets(
        'AC-CH28 R17 lambat${arrives ? '' : ' (varian: R17 tidak pernah sampai)'}: GET saat serah masih tertunda → '
        'tetap tertunda, Hive tetap',
        (tester) async {
          final idb = _Idb();
          final rina = await _v84Rina(w, tester, idb);
          final andiKey = w.fake.state(garudaCode)!.hostKey;
          rina.net.claim = _ClaimNet.slow;
          expect(await w.setup.handOver(garudaCode, w.host.session!.token, 1), isA<LiveOk<int>>());
          await w.cycle(tester);
          expect(idb.log, ['put claimUndo', 'put live', 'put active'], reason: 'simpan dulu, R17 tertahan');
          // Batas tunggu R17 lewat → GET pertama: `hostKey` lama + `handover` masih ada → tertunda.
          await w.settle(tester, SharedSyncController.timeout);
          expect(rina.hiveLive!.claim, isTrue);
          expect(idb.data.containsKey('claimUndo'), isTrue);
          expect(rina.c.read(coHostPromotedProvider), isFalse);
          if (arrives) {
            rina.net.release.complete();
            await w.settle(tester);
            expect(w.fake.state(garudaCode)!.hostKey, sha256Hex(rina.hiveLive!.token).substring(0, 8));
            await w.settle(tester, SharedSyncController.interval);
            expect(rina.c.read(coHostPromotedProvider), isTrue);
            expect(rina.hiveLive!.claim, isFalse);
            expect(idb.data.containsKey('claimUndo'), isFalse);
          } else {
            w.now = w.now.add(const Duration(seconds: 21));
            await w.settle(tester, SharedSyncController.interval);
            expect(idb.data, isEmpty, reason: 'setelah until (handover null) → dipulihkan');
            expect(rina.c.read(coHostPromotedProvider), isFalse);
            expect(w.fake.state(garudaCode)!.hostKey, andiKey);
          }
          w.dispose();
        },
      );
    }

    testWidgets('klaim tertunda (dba): baca saja — semua mutator ditolak, nol tulisan; GET terjawab → boot ulang', (
      tester,
    ) async {
      final idb = _rinaIdb();
      final rina = await _v84Rina(w, tester, idb);
      // R17 `200`, lalu tab tertutup sebelum `live` tanpa `claim` tertulis; boot tanpa internet.
      idb.freezeAfter = 4;
      await _run(tester, _handover(w).handOver(1));
      w.drop(rina.phone);
      idb.freezeAfter = null;
      final net = Net(w.fake)..mode = NetMode.offline;
      final boot = await finishInterruptedClaim(TournamentStore(idb.open()), net.relay, persist: () {});
      expect(boot.pending, isNotNull);
      final before = Map.of(idb.data);
      idb.log.clear();

      var reloads = 0;
      void Function()? online;
      final c = ProviderContainer(
        overrides: [
          tournamentStoreProvider.overrideWithValue(boot.store),
          pendingClaimStoreProvider.overrideWithValue(boot.pending),
          clockProvider.overrideWithValue(() => w.now),
          liveRelayProvider.overrideWithValue(net.relay),
          reloadPageProvider.overrideWithValue(() => reloads++),
          onlineListenerProvider.overrideWithValue((f) {
            online = f;
            return () {};
          }),
          persistStorageProvider.overrideWithValue(() {}),
        ],
      );
      c.listen(claimPendingWatcherProvider, (_, __) {});
      c.listen(liveHostProvider, (_, __) {});
      expect(c.read(claimPendingProvider), isTrue);
      final ctl = c.read(tournamentProvider.notifier);
      final own = c.read(tournamentProvider)!;
      final last = c.read(lastFinishedProvider)!;
      final relayCopy = TournamentCodec.decode(w.relayPayload)!;
      expect(await ctl.resume({'c1': 60}, from: last), CommitResult.invalid);
      expect(await ctl.resume({'c1': 60}, from: own), CommitResult.invalid);
      expect(await ctl.finishNow(), CommitResult.invalid);
      expect(await ctl.generateNextRound(), CommitResult.invalid);
      expect(await ctl.addCourt(name: 'Court 5', colorIndex: 4, bookingMinutes: 60), CommitResult.invalid);
      ctl.startIfNeeded(garudaConfig());
      await ctl.close();
      ctl.adoptRemote(relayCopy);
      await ctl.adoptArchived(relayCopy);
      await ctl.release(own.tournament.id);
      expect(identical(c.read(tournamentProvider), own), isTrue);
      expect(identical(c.read(lastFinishedProvider), last), isTrue);
      expect(boot.store.loadLastSettings(SportType.padel), isNull, reason: 'saveLastSettings ikut ditolak');
      expect(idb.log, isEmpty);
      expect(idb.data, before);

      // GET gagal tiap 10 detik → tetap tertunda; event `online` → GET terjawab → boot ulang.
      await w.settle(tester, SharedSyncController.interval);
      expect(reloads, 0);
      expect(idb.data, before);
      net.mode = NetMode.online;
      online!();
      await w.settle(tester);
      expect(reloads, 1);
      expect(idb.data.containsKey('claimUndo'), isFalse, reason: 'diputuskan di Hive asli, lalu boot ulang');
      c.dispose();
      w.dispose();
    });

    testWidgets('security #4: kunci active ada tapi tak terbaca → R18 active, Hive tidak tersentuh', (tester) async {
      final idb = _Idb();
      final rina = await _v84Rina(w, tester, idb);
      idb.data['active'] = 'rusak';
      expect(rina.store.ownHasRunning(), isFalse, reason: 'snapshot box basi');
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.active);
      expect(idb.log, isEmpty);
      expect(idb.data, {'active': 'rusak'});
      expect(rina.store.ownHasRunning(), isTrue);
      w.dispose();
    });

    test(
      'security #1: tulisan Hive gagal saat boot → tertunda tanpa melempar; berhasil kemudian → dipulihkan',
      () async {
        final own = _rinaOwn(finished: true);
        final idb = _Idb()
          ..data['active'] = own
          ..data['claimUndo'] = jsonEncode(ClaimUndo(active: own).toJson())
          ..failAt = 1;
        final relay = LiveRelay(
          base: Uri.parse('https://relay.test'),
          client: MockClient((_) async => throw http.ClientException('tidak ada internet')),
        );
        final boot = await finishInterruptedClaim(TournamentStore(idb.open()), relay, persist: () {});
        expect(boot.pending, isNotNull);
        expect(idb.data.containsKey('claimUndo'), isTrue);
        idb.failAt = null;
        expect(await ClaimRecovery.finish(TournamentStore(idb.open()), (_) => throw Exception()), ClaimBoot.restored);
        expect(idb.data, {'active': own});
      },
    );

    test(
      'security #2: claimUndo basi (active berubah sesudahnya) → hanya claimUndo dihapus, isi tidak ditimpa',
      () async {
        final stale = _rinaOwn(finished: true);
        final now = _rinaOwn(finished: false);
        final idb = _Idb()
          ..data['active'] = now
          ..data['claimUndo'] = jsonEncode(ClaimUndo(active: stale).toJson());
        expect(await ClaimRecovery.finish(TournamentStore(idb.open()), (_) => throw Exception()), ClaimBoot.restored);
        expect(idb.log, ['delete claimUndo']);
        expect(idb.data, {'active': now});
      },
    );

    testWidgets('security #5: amplop klaim ber-gen null (tab juga gen null) → R18 invalid, nol tulisan Hive', (
      tester,
    ) async {
      await w.startGaruda();
      await w.invite(rinaToken, rinaPin);
      // Diambil sebelum sync Andi melihat `gen` lain dan melepas sesinya (relay tetap menerima tokennya).
      final andiToken = w.host.session!.token;
      // DO tanpa `gen` (relay lama): dua `gen` null tidak membuktikan DO yang sama.
      w.fake.state(garudaCode)!.gen = null;
      final idb = _Idb();
      final rina = await _joinDesignated(w, rinaToken, rinaPin, idb);
      await w.settle(tester);
      expect(rina.phone.active, isNotNull);
      expect(rina.phone.sync.coHostGen, isNull);
      expect(await w.setup.handOver(garudaCode, andiToken, 1), isA<LiveOk<int>>());
      final env = await _envelope(w);
      expect(env.gen, isNull);
      expect(await rina.handover.claim(env, 1), ClaimResult.invalid);
      expect(w.fake.state(garudaCode)!.declined, (slot: 1, reason: 'invalid'));
      expect(claims(), 0);
      expect(idb.log, isEmpty);
      expect(idb.data, isEmpty);
      expect(rina.c.read(coHostPromotedProvider), isFalse);
      w.dispose();
    });

    test(
      'boot: claim tanpa claimUndo → sesi dibuang; claimUndo tak terbaca → dihapus; tanpa klaim → tanpa tulisan',
      () async {
        final own = _rinaOwn(finished: false);
        final live = jsonEncode(
          LiveSession(tournamentId: 'x', code: garudaCode, token: sha256Hex('h'), claim: true).toJson(),
        );
        final idb = _Idb()
          ..data['active'] = own
          ..data['live'] = live;
        var fetched = 0;
        Future<({LiveEnvelope? envelope, bool gone})> fetch(String code) async {
          fetched++;
          throw Exception('tidak dipanggil');
        }

        expect(await ClaimRecovery.finish(TournamentStore(idb.open()), fetch), ClaimBoot.restored);
        expect(idb.data, {'active': own});
        idb.data
          ..['claimUndo'] = '{"active":5}'
          ..['live'] = live;
        expect(await ClaimRecovery.finish(TournamentStore(idb.open()), fetch), ClaimBoot.restored);
        expect(idb.data, {'active': own});
        idb.log.clear();
        expect(await ClaimRecovery.finish(TournamentStore(idb.open()), fetch), ClaimBoot.none);
        expect(idb.log, isEmpty);
        expect(fetched, 0);
      },
    );
  });

  // Browser luar membuka link `#/host/KODE-H` dari "Buka di browser" di WebView Rina (logic.md 22.8b, CH-16).
  group('browser luar (CH-16)', () {
    /// 19O + serah ke Rina (WebView): H = token host Rina di Hive WebView.
    Future<({_Designated rina, String h, String v84Id})> handedToRina(WidgetTester tester) async {
      final rina = await _v84Rina(w, tester, _Idb());
      final v84Id = w.host.c.read(lastFinishedProvider)!.tournament.id;
      expect(await _run(tester, _handover(w).handOver(1)), HandoverResult.handedOver);
      await w.settle(tester);
      return (rina: rina, h: rina.hiveLive!.token, v84Id: v84Id);
    }

    Future<HostLinkBoot> open(WidgetTester tester, _Idb outer, String h, {NetMode net = NetMode.online}) => _run(
      tester,
      takeHostLink(TournamentStore(outer.open()), (Net(w.fake)..mode = net).relay, (code: garudaCode, token: h)),
    );

    /// Permintaan relay selain GET (R17 dan tulisan lain) sejak [from].
    List<String> writesSince(int from) => w.fake.log.skip(from).where((l) => !l.startsWith('GET')).toList();

    testWidgets('22.8b pindah link #/host/K7M2QX-<H> di browser kosong (online): active + live tertulis, tanpa R17', (
      tester,
    ) async {
      final (:rina, :h, :v84Id) = await handedToRina(tester);
      final rev = w.rev;
      final from = w.fake.log.length;
      final outer = _Idb();
      expect(await open(tester, outer, h), HostLinkBoot.moved);
      // Urutan tulis 22.8a langkah 4 (tanpa 4.2: browser kosong), lalu `live` tanpa `claim` dan `claimUndo` dihapus.
      expect(outer.log, ['put claimUndo', 'put live', 'put active', 'put live', 'delete claimUndo']);
      final store = TournamentStore(outer.open());
      final live = store.loadLive()!;
      expect(live.claim, isFalse);
      expect(live.token, h);
      expect(live.gen, w.fake.state(garudaCode)!.gen);
      expect(live.coHosts.map((c) => c.slot), [2], reason: 'Budi tetap co-host');
      expect(store.loadActive()!.tournament.id, v84Id);
      expect(hostsLive(store, garudaCode), isTrue, reason: 'boot alamat biasa = host');
      expect(writesSince(from), isEmpty, reason: 'kepemilikan dibuktikan hostKey, tanpa R17');
      expect(w.rev, rev);
      // WebView asal tidak melepas apa pun.
      expect(rina.hiveLive!.token, h);
      expect(rina.phone.session!.token, h);
      expect(rina.phone.active!.tournament.id, v84Id);
      w.dispose();
    });

    testWidgets(
      '22.8b pindah browser dengan turnamen sendiri yang sudah diakhiri: turnamen itu jadi turnamen terakhir',
      (tester) async {
        final (rina: _, :h, :v84Id) = await handedToRina(tester);
        final outer = _rinaIdb();
        final ownId = _idOf(outer.data['active']!);
        expect(await open(tester, outer, h), HostLinkBoot.moved);
        expect(outer.log, [
          'put claimUndo',
          'put lastFinished',
          'put live',
          'put active',
          'put live',
          'delete claimUndo',
        ]);
        final store = TournamentStore(outer.open());
        expect(store.loadActive()!.tournament.id, v84Id);
        expect(store.loadLastFinished()!.tournament.id, ownId);
        w.dispose();
      },
    );

    testWidgets('22.8b pindah H salah → alamat biasa tanpa tulisan', (tester) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final outer = _rinaIdb();
      final original = Map.of(outer.data);
      expect(await open(tester, outer, sha256Hex('bukan $h')), HostLinkBoot.refused);
      expect(outer.log, isEmpty);
      expect(outer.data, original);
      w.dispose();
    });

    testWidgets('22.8b pindah live tidak ditemukan (404) → alamat biasa tanpa tulisan', (tester) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final outer = _Idb();
      final r = takeHostLink(TournamentStore(outer.open()), Net(w.fake).relay, (code: 'ZZZZZZ', token: h));
      expect(await _run(tester, r), HostLinkBoot.refused);
      expect(outer.log, isEmpty);
      w.dispose();
    });

    testWidgets('22.8b pindah slot aktif berjalan → tanpa tulisan, tanpa GET', (tester) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final outer = _Idb()..data['active'] = _rinaOwn(finished: false);
      final original = Map.of(outer.data);
      final from = w.fake.log.length;
      expect(await open(tester, outer, h), HostLinkBoot.running);
      expect(outer.log, isEmpty);
      expect(outer.data, original);
      expect(w.fake.log.length, from);
      w.dispose();
    });

    testWidgets('keputusan 183: slot berjalan + link tidak sah atau offline → running tanpa GET, tanpa tulisan', (
      tester,
    ) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final outer = _Idb()..data['active'] = _rinaOwn(finished: false);
      final original = Map.of(outer.data);
      final from = w.fake.log.length;
      expect(await open(tester, outer, sha256Hex('bukan $h')), HostLinkBoot.running, reason: 'H salah');
      expect(await open(tester, outer, h, net: NetMode.offline), HostLinkBoot.running, reason: 'tanpa internet');
      final r = takeHostLink(TournamentStore(outer.open()), Net(w.fake).relay, (code: 'ZZZZZZ', token: h));
      expect(await _run(tester, r), HostLinkBoot.running, reason: 'live tidak ada');
      expect(outer.log, isEmpty);
      expect(outer.data, original);
      expect(w.fake.log.length, from);
      w.dispose();
    });

    testWidgets('keputusan 183: turnamen yang sama sudah di browser ini (diketuk dua kali) → same, tanpa tulisan', (
      tester,
    ) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      // Sesudah pindah pertama: turnamen berjalan di slot aktif + `live` berkode link ini.
      final outer = _Idb()
        ..data['active'] = _rinaOwn(finished: false)
        ..data['live'] = jsonEncode(LiveSession(tournamentId: 'x', code: garudaCode, token: h).toJson());
      final original = Map.of(outer.data);
      final from = w.fake.log.length;
      expect(await open(tester, outer, h), HostLinkBoot.same);
      expect(outer.log, isEmpty);
      expect(outer.data, original);
      expect(w.fake.log.length, from, reason: 'tanpa GET');
      w.dispose();
    });

    testWidgets('22.8b pindah offline → coba lagi tanpa tulisan; online → pindah', (tester) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final outer = _Idb();
      expect(await open(tester, outer, h, net: NetMode.offline), HostLinkBoot.offline);
      expect(await open(tester, outer, h, net: NetMode.stall), HostLinkBoot.offline, reason: 'batas tunggu 5 detik');
      // Batas tunggu klien relay (15 detik) untuk GET yang macet habis dulu.
      await tester.pump(const Duration(seconds: 15));
      expect(outer.log, isEmpty);
      expect(await open(tester, outer, h), HostLinkBoot.moved, reason: 'link tetap di address bar, boot mengulang');
      w.dispose();
    });

    testWidgets('22.8b pindah gen beda (sesi lama browser ini untuk kode yang sama) → tanpa tulisan', (tester) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final stale = LiveSession(tournamentId: 'x', code: garudaCode, token: sha256Hex('lama'), gen: '0123456789abcdef');
      final outer = _Idb()..data['live'] = jsonEncode(stale.toJson());
      expect(w.fake.state(garudaCode)!.gen, isNot(stale.gen));
      expect(await open(tester, outer, h), HostLinkBoot.refused);
      expect(outer.log, isEmpty);
      w.dispose();
    });

    testWidgets('22.8b pindah payload tidak sah atau env.gen null → refused tanpa tulisan', (tester) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final live = w.fake.lives[garudaCode]!;
      w.fake.lives[garudaCode] = (token: live.token, rev: live.rev, payload: 'bukan turnamen');
      final bad = _Idb();
      expect(await open(tester, bad, h), HostLinkBoot.refused, reason: 'payload tidak sah');
      expect(bad.log, isEmpty);
      w.fake.lives[garudaCode] = live;
      w.fake.state(garudaCode)!.gen = null;
      final noGen = _Idb();
      expect(await open(tester, noGen, h), HostLinkBoot.refused, reason: 'env.gen null');
      expect(noGen.log, isEmpty);
      w.dispose();
    });

    testWidgets('22.8b pindah klaim lama belum diputuskan (claimUndo) atau simpanan tidak terbuka → tanpa tulisan', (
      tester,
    ) async {
      final (rina: _, :h, v84Id: _) = await handedToRina(tester);
      final outer = _Idb()..data['claimUndo'] = '{}';
      expect(await open(tester, outer, h), HostLinkBoot.refused);
      expect(outer.log, isEmpty);
      expect(
        await _run(tester, takeHostLink(null, Net(w.fake).relay, (code: garudaCode, token: h))),
        HostLinkBoot.refused,
      );
      w.dispose();
    });
  });
}
