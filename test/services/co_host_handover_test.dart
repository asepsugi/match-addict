import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/core/app_version.dart';
import 'package:match_addict/features/live/handover.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/sha256.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';

import 'co_host_fixture.dart';

/// Serah host, sisi HP host lama (logic.md 22.8a; sisi HP yang ditunjuk = CH-13): `HandoverController.handOver`,
/// pelepasan, baris dialog. Klaim HP ditunjuk ditiru langsung ke relay (R17/R18). Nama test = ID PRD (22.12).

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
}
