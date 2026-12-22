import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/core/app_version.dart';
import 'package:match_addict/features/live/handover.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/sha256.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'co_host_fixture.dart';

/// Alur host co-host (logic.md 22.8 + sisi host lama 22.8a): undang, cabut, cabut semua offline (takeover), Akhiri tanpa
/// cabut, Hentikan, buang turnamen + `liveTrash`, mulai tanpa serah, sesi `claim`. Nama test = ID PRD (22.12).

const _s129 = [SetScore(side1: 12, side2: 9)];
const _s138 = [SetScore(side1: 13, side2: 8)];

/// Gita, undangan Co-host 2 berikutnya (19G, PIN 0592).
const _gitaToken = 'GTA7M2Q9K4X8P3N6C5R2';

List<(int, int)> _sd(List<SetScore> sets) => [for (final s in sets) (s.side1, s.side2)];

int _count(CoHostWorld w, String line) => w.fake.log.where((l) => l == line).length;

LiveHostController _live(CoHostWorld w) => w.host.c.read(liveHostProvider.notifier);

/// 19.30 seperti `startGaruda`, tapi live belum menyala (undang = R2).
Future<void> _garudaNoLive(CoHostWorld w) async {
  w.openHost();
  w.host.ctl.startIfNeeded(garudaConfig());
  for (var r = 0; r < 2; r++) {
    w.now = w.now.add(const Duration(minutes: 15));
    for (final m in w.host.active!.matchesOfRound(w.host.active!.roundCount)) {
      w.host.ctl.submitScore(m.id, _s129);
    }
    w.host.ctl.generateNextRound();
  }
}

/// Sesi tab baru untuk token co-host (R13 dengan PIN benar): untuk R14/R15/R17/R18 langsung ke relay.
Future<String> _bearer(CoHostWorld w, String token, String pin, {bool active = false}) async {
  final r = await w.setup.checkPin(garudaCode, token, pin: pin, app: appVersion, active: active);
  return '$token.${(r as LiveOk<({String session, int slot})>).value.session}';
}

/// Turnamen baru di HP host ("Mabar Minggu"): config baru = turnamen baru (`startIfNeeded`).
TournamentConfig _minggu() => garudaConfig();

/// Jaringan HP host yang meneruskan ke relay tiruan tapi bisa menahan balasan (relay sudah memproses, jawabannya
/// terlambat), memperlambat GET, atau menggagalkan PUT.
class _Gate {
  final CoHostWorld w;
  _Gate(this.w);

  bool Function(http.Request req) holdIf = (_) => true;
  Completer<void>? hold;
  Duration getDelay = Duration.zero;
  bool failPut = false;

  late final relay = LiveRelay(
    base: Uri.parse('https://relay.test'),
    client: MockClient((req) async {
      if (failPut && req.method == 'PUT') throw http.ClientException('tidak ada internet');
      final copy = http.Request(req.method, req.url)
        ..headers.addAll(req.headers)
        ..bodyBytes = req.bodyBytes;
      final res = await http.Response.fromStream(await w.fake.client.send(copy));
      if (req.method == 'GET' && getDelay > Duration.zero) await Future<void>.delayed(getDelay);
      final h = hold;
      if (h != null && holdIf(req)) await h.future;
      return res;
    }),
  );

  List<Override> get overrides => [liveRelayProvider.overrideWithValue(relay)];

  void open() {
    hold?.complete();
    hold = null;
  }
}

int _getCount(CoHostWorld w) => w.fake.log.where((l) => l.startsWith('GET')).length;

void main() {
  late CoHostWorld w;
  setUp(() => w = CoHostWorld());

  group('AC-CH2 undang', () {
    testWidgets('live mati → R2: kode baru + slot 1 + PIN; PIN dan token tidak disimpan', (tester) async {
      await _garudaNoLive(w);
      w.fake.nextCodes.add(garudaCode);
      w.fake.nextInvites.add((token: rinaToken, pin: rinaPin));
      final r = await _live(w).inviteCoHost();
      expect(r.status, CoHostInviteStatus.invited);
      expect(r.code, garudaCode);
      expect(r.invite!.slot, 1);
      expect(r.invite!.pin, rinaPin);
      expect(r.link, LiveRelay.coHostLink(garudaCode, rinaToken));
      expect(r.link, isNot(contains(rinaPin)));
      expect(_count(w, 'POST'), 1, reason: 'satu permintaan R2');
      final s = w.host.session!;
      expect(s.code, garudaCode);
      expect(s.coHosts, [const CoHostRef(slot: 1, id: '4HTW')]);
      expect(s.gen, w.fake.state(garudaCode)!.gen);
      expect(w.host.c.read(sharedSyncProvider), isTrue, reason: 'mode bersama');
      final raw = jsonEncode(w.host.store.loadLive()!.toJson());
      expect(raw, isNot(contains(rinaToken)));
      expect(raw, isNot(contains(rinaPin)));
      expect(TournamentCodec.decode(w.relayPayload)!.tournament.id, w.host.active!.tournament.id);
      await w.settle(tester);
      w.dispose();
    });

    testWidgets('live menyala → R9 dengan payload (0 co-host), lalu R9 tanpa body; kode sama', (tester) async {
      await w.startGaruda();
      final rev = w.rev;
      w.fake.nextInvites
        ..add((token: rinaToken, pin: rinaPin))
        ..add((token: budiToken, pin: budiPin));
      final first = await _live(w).inviteCoHost();
      expect(first.status, CoHostInviteStatus.invited);
      expect(first.code, garudaCode);
      expect(first.invite!.pin, rinaPin);
      expect(w.rev, rev + 1, reason: 'payload ditulis relay seperti R5');
      final second = await _live(w).inviteCoHost();
      expect(second.invite!.slot, 2);
      expect(second.invite!.pin, budiPin);
      expect(w.rev, rev + 1, reason: 'R9 tanpa body: payload dan rev tidak disentuh');
      expect(w.host.session!.code, garudaCode);
      expect(w.host.session!.coHosts.map((c) => (c.slot, c.id)), [(1, '4HTW'), (2, '9KQP')]);
      expect(w.host.store.loadLive()!.coHosts.length, 2, reason: 'coHosts tersimpan');
      await w.settle(tester);
      w.dispose();
    });

    testWidgets('jaringan putus → tidak ada sesi baru, live tetap; 413 → tooLarge', (tester) async {
      await _garudaNoLive(w);
      w.host.net.mode = NetMode.offline;
      expect((await _live(w).inviteCoHost()).status, CoHostInviteStatus.offline);
      expect(w.host.session, isNull);
      expect(w.fake.lives, isEmpty);

      w.host.net.mode = NetMode.online;
      w.fake.nextCodes.add(garudaCode);
      expect(await _live(w).start(), LiveStartResult.started);
      final before = w.host.session!;
      final rev = w.rev;
      w.host.net.mode = NetMode.offline;
      expect((await _live(w).inviteCoHost()).status, CoHostInviteStatus.offline);
      expect(w.host.session!.code, before.code);
      expect(w.host.session!.coHosts, isEmpty);
      expect(w.fake.state(garudaCode)!.cohosts, isEmpty);
      expect(w.rev, rev);

      w.host.net.mode = NetMode.online;
      w.fake.tooLarge = true;
      expect((await _live(w).inviteCoHost()).status, CoHostInviteStatus.tooLarge);
      expect(w.host.session!.coHosts, isEmpty);
      w.fake.tooLarge = false;
      await w.settle(tester, const Duration(seconds: 31));
      w.dispose();
    });

    testWidgets('R5 tanpa syarat yang berjalan ditunggu sebelum R9 (co-host baru tidak tercabut)', (tester) async {
      await w.startGaruda();
      // Kiriman R5 menggantung (sinyal hilang) saat undang ditekan.
      w.host.net.mode = NetMode.stall;
      w.host.ctl.submitScore(w.host.match('Court 1').id, _s138);
      await w.settle(tester);
      w.fake.nextInvites.add((token: rinaToken, pin: rinaPin));
      final invite = _live(w).inviteCoHost();
      w.host.net.mode = NetMode.online;
      await w.settle(tester, const Duration(seconds: 5));
      expect(_count(w, 'POST K7M2QX cohosts'), 0, reason: 'R9 menunggu R5 selesai');
      // Batas tunggu klien 15 detik memutus R5, baru R9.
      await w.settle(tester, const Duration(seconds: 11));
      expect((await invite).status, CoHostInviteStatus.invited);
      expect(_count(w, 'POST K7M2QX cohosts'), 1);
      await w.settle(tester, const Duration(seconds: 31));
      expect(w.fake.state(garudaCode)!.cohosts.map((c) => c.id), ['4HTW'], reason: 'tidak ada R5 sesudah R9');
      expect(_sd(w.fake.latest(garudaCode)!.matchById(w.host.match('Court 1').id)!.sets), _sd(_s138));
      w.dispose();
    });
  });

  testWidgets('AC-CH9 19F: host offline → Cabut semua; host isi C2 lokal; Rina C3; online → R5 = salinan host', (
    tester,
  ) async {
    await w.startShared(tester);
    final rina = w.rina!;
    w.host.net.mode = NetMode.offline;
    await w.cycle(tester);
    await w.cycle(tester);
    expect(w.host.view!.offline, isTrue);

    _live(w).revokeAllOffline();
    expect(w.host.session!.coHosts, isEmpty);
    expect(w.host.c.read(sharedSyncProvider), isFalse, reason: 'mode sendiri seketika');
    final c2 = w.host.match('Court 2');
    expect(await w.host.ctl.submitScore(c2.id, _s138), CommitResult.saved);
    await w.settle(tester);
    expect(w.host.c.read(liveHostProvider)!.waiting, isTrue, reason: 'Menunggu internet');

    final c3 = rina.match('Court 3');
    expect(await rina.ctl.submitScore(c3.id, _s129), CommitResult.saved, reason: 'token Rina belum dicabut di relay');
    final v61 = w.rev;

    w.host.net.mode = NetMode.online;
    await w.settle(tester, LiveHostController.retryDelay);
    expect(w.rev, v61 + 1, reason: 'v62');
    expect(w.relayPayload, TournamentCodec.encode(w.host.active!));
    final relay = w.fake.latest(garudaCode)!;
    expect(_sd(relay.matchById(c2.id)!.sets), _sd(_s138));
    expect(relay.matchById(c3.id)!.status, MatchStatus.pending);
    expect(w.fake.state(garudaCode)!.cohosts, isEmpty);
    await w.cycle(tester);
    expect(rina.view!.status, SyncStatus.revoked);
    expect(w.budi!.view!.status, SyncStatus.revoked);
    expect(rina.match('Court 3').status, MatchStatus.pending);
    w.dispose();
  });

  group('AC-CH9 slot-terakhir', () {
    Future<void> revokeArchivedOffline(WidgetTester tester) async {
      await w.startShared(tester);
      await w.host.ctl.close();
      w.host.net.mode = NetMode.offline;
      _live(w).revokeAllOffline();
      await w.settle(tester);
      expect(w.host.session!.coHosts, isEmpty);
      expect(w.host.session!.takeover, isTrue);
      expect(w.host.store.loadLive()!.takeover, isTrue);
      expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 3').id, _s129), CommitResult.saved);
    }

    testWidgets('takeover → R5 dengan salinan slot terakhir saat online, kunci terhapus', (tester) async {
      await revokeArchivedOffline(tester);
      final rev = w.rev;
      w.host.net.mode = NetMode.online;
      await w.settle(tester, LiveHostController.retryDelay);
      expect(w.rev, rev + 1);
      expect(w.relayPayload, TournamentCodec.encode(w.host.c.read(lastFinishedProvider)!));
      expect(w.host.session!.takeover, isFalse);
      expect(w.host.store.loadLive()!.takeover, isFalse);
      expect(w.host.active, isNull, reason: 'slot aktif tidak disentuh');
      await w.cycle(tester);
      expect(w.rina!.view!.status, SyncStatus.revoked);
      w.dispose();
    });

    testWidgets('juga setelah app dibuka ulang', (tester) async {
      await revokeArchivedOffline(tester);
      final store = w.host.store;
      w.drop(w.host);
      final rev = w.rev;
      w.openHost(store: store);
      await w.settle(tester);
      expect(w.rev, rev + 1);
      expect(w.relayPayload, TournamentCodec.encode(store.loadLastFinished()!));
      expect(store.loadLive()!.takeover, isFalse);
      w.dispose();
    });
  });

  testWidgets('AC-CH10: Cabut slot 2 (R10) → Budi revoked ≤ 1 ambil, Rina tetap bisa, link Budi = penonton', (
    tester,
  ) async {
    await w.startShared(tester);
    expect(await _live(w).revokeCoHost(2), CoHostRevokeStatus.done);
    expect(w.host.session!.coHosts.map((c) => c.slot), [1]);
    expect(w.host.c.read(sharedSyncProvider), isTrue);
    await w.cycle(tester);
    expect(w.budi!.view!.status, SyncStatus.revoked);
    expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 1').id, _s129), CommitResult.saved);
    final pin = await w.setup.checkPin(garudaCode, budiToken, pin: budiPin, app: appVersion, active: false);
    expect(
      (pin as LiveRefused).reason,
      LiveRefusal.revoked,
      reason: 'link Budi dibuka lagi → penonton tanpa layar PIN',
    );
    w.dispose();
  });

  testWidgets('AC-CH10 cabut "Link mati" + jaringan putus → tidak berubah', (tester) async {
    await w.startShared(tester);
    w.fake.state(garudaCode)!.cohosts.first.dead = true;
    w.fake.state(garudaCode)!.meta++;
    await w.cycle(tester);
    expect(w.host.session!.coHosts.first.dead, isTrue);
    w.host.net.mode = NetMode.offline;
    expect(await _live(w).revokeCoHost(1), CoHostRevokeStatus.offline);
    expect(await _live(w).revokeAllCoHosts(), CoHostRevokeStatus.offline);
    expect(w.host.session!.coHosts.length, 2, reason: 'asumsi A-2: tidak berubah');
    w.host.net.mode = NetMode.online;
    expect(await _live(w).revokeCoHost(1), CoHostRevokeStatus.done);
    expect(w.host.session!.coHosts.map((c) => c.slot), [2]);
    w.dispose();
  });

  testWidgets('AC-CH11 19G: R9 409 full; cabut 2 → undang → slot 2 id + PIN baru; token Budi lama 403', (tester) async {
    await w.startShared(tester);
    expect((await _live(w).inviteCoHost()).status, CoHostInviteStatus.failed, reason: '409 full');
    expect(w.host.session!.coHosts.length, 2);
    expect(await _live(w).revokeCoHost(2), CoHostRevokeStatus.done);
    w.fake.nextInvites.add((token: _gitaToken, pin: '0592'));
    final gita = await _live(w).inviteCoHost();
    expect(gita.invite!.slot, 2);
    expect(gita.invite!.pin, '0592');
    expect(w.host.session!.coHosts.map((c) => (c.slot, c.id)), [(1, '4HTW'), (2, 'GTA7')]);
    await w.cycle(tester);
    expect(await w.budi!.ctl.submitScore(w.budi!.match('Court 1').id, _s129), CommitResult.revoked);
    final again = await w.setup.checkPin(garudaCode, budiToken, pin: budiPin, app: appVersion, active: false);
    expect((again as LiveRefused).reason, LiveRefusal.revoked);
    w.dispose();
  });

  testWidgets('AC-CH12 19H: Akhiri / Lanjutkan dari co-host tanpa cabut; Selesai → slot terakhir tetap mengadopsi', (
    tester,
  ) async {
    await w.startShared(tester);
    final rina = w.rina!;
    final budi = w.budi!;
    w.now = DateTime(2026, 12, 11, 21, 55);
    expect(await rina.ctl.finishNow(), CommitResult.saved);
    await w.cycle(tester);
    expect(w.host.active!.tournament.isFinished, isTrue);
    expect(w.fake.state(garudaCode)!.cohosts.length, 2);
    expect(w.host.session!.coHosts.length, 2);

    w.now = DateTime(2026, 12, 11, 22);
    expect(await budi.ctl.resume({'c1': 60, 'c2': 60}), CommitResult.saved);
    await w.cycle(tester);
    expect(w.host.active!.tournament.isFinished, isFalse);
    expect(w.host.session!.coHosts.length, 2);

    w.now = DateTime(2026, 12, 11, 23, 5);
    expect(await rina.ctl.finishNow(), CommitResult.saved);
    await w.cycle(tester);
    await w.host.ctl.close();
    expect(TournamentCodec.encode(w.host.c.read(lastFinishedProvider)!), w.relayPayload, reason: 'v84');
    expect(w.fake.log.where((l) => l.contains('cohosts') && l.startsWith('DELETE')), isEmpty, reason: 'tanpa revoke');
    expect(w.fake.state(garudaCode)!.cohosts.length, 2);

    // Tetap mengadopsi: Budi Lanjutkan lagi dari Jadwal → turnamen kembali aktif di HP host (22.4a).
    w.now = DateTime(2026, 12, 11, 23, 10);
    expect(await budi.ctl.resume({'c1': 60}), CommitResult.saved);
    await w.cycle(tester);
    expect(TournamentCodec.encode(w.host.active!), w.relayPayload);
    expect(w.host.view!.role, SyncRole.host);
    expect(w.host.session!.coHosts.length, 2);
    w.dispose();
  });

  group('AC-CH13', () {
    testWidgets('Hapus & mulai baru online tanpa serah → R12, co-host gone', (tester) async {
      await w.startShared(tester);
      w.host.ctl.startIfNeeded(_minggu());
      await w.settle(tester);
      expect(w.fake.lives.containsKey(garudaCode), isFalse);
      expect(w.host.session, isNull);
      expect(w.host.store.loadLiveTrash(), isEmpty);
      await w.cycle(tester);
      expect(w.rina!.view!.status, SyncStatus.gone);
      expect(w.budi!.view!.status, SyncStatus.gone);
      w.dispose();
    });

    testWidgets('offline → liveTrash, lalu R12 saat app mulai online', (tester) async {
      await w.startShared(tester);
      final token = w.host.session!.token;
      w.host.net.mode = NetMode.offline;
      w.host.ctl.startIfNeeded(_minggu());
      await w.settle(tester);
      expect(w.host.session, isNull);
      expect(w.host.store.loadLiveTrash(), [(code: garudaCode, token: token)]);
      expect(w.fake.lives.containsKey(garudaCode), isTrue);

      final store = w.host.store;
      w.drop(w.host);
      w.openHost(store: store);
      await w.settle(tester);
      expect(w.fake.lives.containsKey(garudaCode), isFalse);
      expect(store.loadLiveTrash(), isEmpty);
      await w.cycle(tester);
      expect(w.rina!.view!.status, SyncStatus.gone);
      w.dispose();
    });

    testWidgets('liveTrash juga dikosongkan setelah kiriman berhasil; 403/404 membuang entri', (tester) async {
      await w.startGaruda();
      final store = w.host.store;
      await store.saveLiveTrash([(code: 'ZZZZZZ', token: 'a' * 64), (code: 'YYYYYY', token: 'b' * 64)]);
      w.fake.nextCodes.add('ZZZZZZ');
      final other = await w.setup.create('{"schema":2,"tournament":{}}');
      expect(other.code, 'ZZZZZZ');
      w.host.ctl.submitScore(w.host.match('Court 1').id, _s138);
      await w.settle(tester);
      expect(store.loadLiveTrash(), isEmpty, reason: '403 (token lain) dan 204 (tidak ada) → dibuang');
      expect(w.fake.lives.containsKey('ZZZZZZ'), isTrue, reason: 'token salah tidak menghapus live orang lain');
      w.dispose();
    });

    testWidgets('Hentikan → R12, semua co-host gone', (tester) async {
      await w.startShared(tester);
      expect(await _live(w).stop(), isTrue);
      expect(w.host.session, isNull);
      await w.cycle(tester);
      expect(w.rina!.view!.status, SyncStatus.gone);
      expect(w.budi!.view!.status, SyncStatus.gone);
      w.dispose();
    });
  });

  testWidgets('AC-CH19: setelah 19A, Cabut semua, relay dihapus → Hive host memuat semua skor', (tester) async {
    await w.startShared(tester, withBudi: false);
    final rina = w.rina!;
    for (final court in ['Court 2', 'Court 3', 'Court 4', 'Court 1']) {
      expect(await rina.ctl.submitScore(rina.match(court).id, _s129), CommitResult.saved);
    }
    expect(await rina.ctl.generateNextRound(), CommitResult.saved);
    final v45 = w.relayPayload;
    expect(await _live(w).revokeAllCoHosts(), CoHostRevokeStatus.done);
    expect(w.host.session!.coHosts, isEmpty);
    expect(w.host.c.read(sharedSyncProvider), isFalse);
    w.fake.lives.remove(garudaCode);
    await w.settle(tester);
    expect(TournamentCodec.encode(w.host.store.loadActive()!), v45);
    expect(w.host.active!.roundCount, 4);
    w.dispose();
  });

  testWidgets('AC-CH24: Akhiri; Cabut slot 1; Cabut slot 2 → slot > 0 tetap mode bersama, 0 → mode sendiri', (
    tester,
  ) async {
    await w.startShared(tester);
    expect(await w.host.ctl.finishNow(), CommitResult.saved);
    expect(w.host.session!.coHosts.length, 2, reason: 'Akhiri tidak mencabut');
    expect(await _live(w).revokeCoHost(1), CoHostRevokeStatus.done);
    expect(w.host.session!.coHosts.map((c) => c.slot), [2]);
    expect(w.host.c.read(sharedSyncProvider), isTrue);
    expect(await _live(w).revokeCoHost(2), CoHostRevokeStatus.done);
    expect(w.host.session!.coHosts, isEmpty);
    expect(w.host.c.read(sharedSyncProvider), isFalse);
    expect(w.host.c.read(sharedSyncViewProvider), isNull);
    w.dispose();
  });

  group('AC-CH29', () {
    testWidgets('19P-tanpa: mulai tanpa menunjuk, turnamen di slot terakhir → R11, live tetap, mode sendiri', (
      tester,
    ) async {
      await w.startShared(tester);
      final id = w.host.active!.tournament.id;
      await w.host.ctl.close();
      await _live(w).startWithoutHandover();
      expect(_count(w, 'DELETE K7M2QX cohosts'), 1);
      expect(w.host.session!.coHosts, isEmpty);
      expect(w.host.session!.code, garudaCode);
      w.host.ctl.startIfNeeded(_minggu());
      await w.settle(tester);
      expect(w.fake.lives.containsKey(garudaCode), isTrue, reason: 'live tetap');
      expect(w.host.c.read(lastFinishedProvider)!.tournament.id, id);
      await w.cycle(tester);
      expect(w.rina!.view!.status, SyncStatus.revoked);
      w.dispose();
    });

    testWidgets('19P-tanpa lalu undang di turnamen baru → R2 kode baru, live lama tetap (uji HP 3.11.0)', (
      tester,
    ) async {
      await w.startShared(tester);
      await w.host.ctl.close();
      await _live(w).startWithoutHandover();
      w.host.ctl.startIfNeeded(_minggu());
      await w.settle(tester);
      const minggu = 'B3NW8T';
      w.fake.nextCodes.add(minggu);
      w.fake.nextInvites.add((token: _gitaToken, pin: '0592'));
      final r = await _live(w).inviteCoHost();
      expect(r.status, CoHostInviteStatus.invited);
      expect(r.code, minggu);
      final s = w.host.session!;
      expect(s.code, minggu);
      expect(s.tournamentId, w.host.active!.tournament.id);
      expect(s.coHosts.single.slot, 1);
      expect(w.fake.lives.containsKey(garudaCode), isTrue, reason: 'live lama tidak dihapus');
      expect(TournamentCodec.decode(w.fake.lives[minggu]!.payload)!.tournament.id, w.host.active!.tournament.id);
      await w.settle(tester);
      w.dispose();
    });

    testWidgets('19P-tanpa offline → jalur Cabut semua tanpa internet (takeover)', (tester) async {
      await w.startShared(tester);
      await w.host.ctl.close();
      w.host.net.mode = NetMode.offline;
      await _live(w).startWithoutHandover();
      expect(w.host.session!.coHosts, isEmpty);
      expect(w.host.session!.takeover, isTrue);
      w.host.net.mode = NetMode.online;
      await w.settle(tester, LiveHostController.retryDelay);
      expect(w.host.session!.takeover, isFalse);
      expect(w.fake.state(garudaCode)!.cohosts, isEmpty);
      w.dispose();
    });

    testWidgets('19Q: host offline → dialog lama; Hapus & mulai baru → liveTrash → R12 saat online, co-host gone', (
      tester,
    ) async {
      await w.startShared(tester);
      final handover = w.host.c.read(handoverProvider.notifier);
      await w.cycle(tester);
      expect(handover.rows()!.where((r) => r.enabled).length, 2);
      w.host.net.mode = NetMode.offline;
      await w.cycle(tester);
      await w.cycle(tester);
      expect(handover.rows(), isEmpty, reason: 'dialog lama + "Co-host ikut dicabut."');
      await _live(w).startWithoutHandover();
      w.host.ctl.startIfNeeded(_minggu());
      await w.settle(tester);
      expect(w.host.store.loadLiveTrash().single.code, garudaCode);
      final store = w.host.store;
      w.drop(w.host);
      w.openHost(store: store);
      await w.settle(tester);
      await w.cycle(tester);
      expect(w.rina!.view!.status, SyncStatus.gone);
      expect(w.budi!.view!.status, SyncStatus.gone);
      w.dispose();
    });
  });

  testWidgets('22.6: LiveHostController tidak memuat sesi claim: true (tanpa DELETE saat turnamen lain)', (
    tester,
  ) async {
    final store = TournamentStore.memory();
    await store.saveLive(
      LiveSession(tournamentId: 'serah', code: garudaCode, token: sha256Hex('host-baru'), claim: true),
    );
    w.openHost(store: store);
    expect(w.host.c.read(liveHostProvider), isNull);
    w.host.ctl.startIfNeeded(garudaConfig());
    await w.settle(tester);
    expect(w.fake.log, isEmpty, reason: 'tidak ada R12 dengan token klaim');
    expect(store.loadLive()!.claim, isTrue, reason: 'hanya boot klaim yang menyelesaikannya');
    expect(store.loadLiveTrash(), isEmpty);
    w.dispose();
  });

  testWidgets('22.8a: 403 pada R5 + hostKey lain (gen sama) → pelepasan tanpa R12', (tester) async {
    await w.startShared(tester, withBudi: false);
    final id = w.host.active!.tournament.id;
    await w.host.ctl.close();
    // Serah sampai di relay saat HP host tanpa internet, lalu host mulai tanpa menunjuk (19.4 o "internet putus").
    w.host.net.mode = NetMode.offline;
    final s = w.host.session!;
    expect(await w.setup.handOver(garudaCode, s.token, 1), isA<LiveOk<int>>());
    final rina = await _bearer(w, rinaToken, rinaPin);
    final claim = await w.setup.claim(garudaCode, rina, ifMatch: w.rev, tokenHash: sha256Hex(sha256Hex('rina')));
    expect(claim, isA<LiveOk<({int rev, int meta, String hostKey})>>());
    await _live(w).startWithoutHandover();
    expect(w.host.session!.takeover, isTrue);
    expect(w.host.c.read(lastFinishedProvider)!.tournament.id, id);

    w.host.net.mode = NetMode.online;
    await w.settle(tester, LiveHostController.retryDelay);
    expect(w.host.session, isNull);
    expect(w.host.c.read(lastFinishedProvider), isNull);
    expect(w.host.store.loadLastFinished(), isNull);
    expect(w.host.c.read(handedOverNoticeProvider)!.slot, 1);
    expect(w.fake.lives.containsKey(garudaCode), isTrue, reason: 'tanpa R12');
    expect(w.host.store.loadLiveTrash(), isEmpty);
    w.dispose();
  });

  group('keputusan review CH-6', () {
    testWidgets('AC-CH9 19F GET lambat: amplop lama tidak mengembalikan co-host; R5 terkirim saat online', (
      tester,
    ) async {
      final gate = _Gate(w);
      await w.startShared(tester, hostOverrides: gate.overrides);
      // Ambil host berjalan; relay menjawab dengan 2 co-host, balasannya terlambat.
      gate
        ..holdIf = ((r) => r.method == 'GET')
        ..hold = Completer<void>()
        ..failPut = true;
      await w.settle(tester, SharedSyncController.interval);
      _live(w).revokeAllOffline();
      expect(w.host.session!.coHosts, isEmpty);
      gate.open();
      await w.settle(tester);
      expect(w.host.session!.coHosts, isEmpty, reason: 'amplop lama dibuang');
      expect(w.host.c.read(sharedSyncProvider), isFalse);
      gate.failPut = false;
      await w.settle(tester, LiveHostController.retryDelay);
      expect(w.fake.state(garudaCode)!.cohosts, isEmpty, reason: 'R5 takeover terkirim');
      expect(w.relayPayload, TournamentCodec.encode(w.host.active!));
      w.dispose();
    });

    testWidgets('AC-CH2 perubahan selama undang (R9 + payload) tidak tertimpa adopsi pertama', (tester) async {
      final gate = _Gate(w);
      await w.startGaruda(hostOverrides: gate.overrides);
      gate
        ..holdIf = ((r) => r.method == 'POST')
        ..hold = Completer<void>();
      w.fake.nextInvites.add((token: rinaToken, pin: rinaPin));
      final invite = _live(w).inviteCoHost();
      await w.settle(tester);
      final c1 = w.host.match('Court 1');
      w.host.ctl.submitScore(c1.id, _s138);
      gate.open();
      expect((await invite).status, CoHostInviteStatus.invited);
      await w.cycle(tester);
      expect(_sd(w.host.active!.matchById(c1.id)!.sets), _sd(_s138));
      // `rev` dari jawaban: tulisan pertama langsung bersyarat, tanpa ambil dasar.
      final c2 = w.host.match('Court 2');
      expect(await w.host.ctl.submitScore(c2.id, _s129), CommitResult.saved);
      w.dispose();
    });

    testWidgets('AC-CH2 R2: rev/meta dari jawaban → ambil pertama 204, tulisan pertama saved', (tester) async {
      await _garudaNoLive(w);
      w.fake.nextCodes.add(garudaCode);
      w.fake.nextInvites.add((token: rinaToken, pin: rinaPin));
      expect((await _live(w).inviteCoHost()).status, CoHostInviteStatus.invited);
      await w.settle(tester);
      expect(await w.host.ctl.submitScore(w.host.match('Court 1').id, _s138), CommitResult.saved);
      w.dispose();
    });

    testWidgets('AC-CH2 undang kedua: ambil yang sedang jalan dibuang, daftar lama tidak muncul', (tester) async {
      final gate = _Gate(w);
      await w.startShared(tester, withBudi: false, hostOverrides: gate.overrides);
      // `meta` naik → ambil berikutnya membawa amplop (daftar: slot 1 saja), balasannya tertahan.
      w.fake.state(garudaCode)!.meta++;
      gate
        ..holdIf = ((r) => r.method == 'GET')
        ..hold = Completer<void>();
      await w.settle(tester, SharedSyncController.interval);
      w.fake.nextInvites.add((token: budiToken, pin: budiPin));
      expect((await _live(w).inviteCoHost()).status, CoHostInviteStatus.invited);
      expect(w.host.session!.coHosts.map((c) => c.slot), [1, 2]);
      gate.open();
      await w.settle(tester);
      expect(w.host.session!.coHosts.map((c) => c.slot), [1, 2]);
      w.dispose();
    });

    testWidgets('ketuk ganda Undang saat live mati → satu R2', (tester) async {
      await _garudaNoLive(w);
      w.fake.nextCodes.add(garudaCode);
      w.fake.nextInvites.add((token: rinaToken, pin: rinaPin));
      final a = _live(w).inviteCoHost();
      final b = _live(w).inviteCoHost();
      expect((await b).status, CoHostInviteStatus.failed);
      expect((await a).status, CoHostInviteStatus.invited);
      expect(_count(w, 'POST'), 1);
      await w.settle(tester);
      w.dispose();
    });

    testWidgets('403 R5 sesi tanpa gen (live 3.10) → tanpa GET, sesi null, turnamen tetap', (tester) async {
      await w.startGaruda();
      final s = w.host.session!;
      w.host.c
          .read(liveSessionProvider.notifier)
          .set(LiveSession(tournamentId: s.tournamentId, code: s.code, token: s.token));
      w.fake.state(garudaCode)!.tokenHash = sha256Hex('token-lain');
      final gets = _getCount(w);
      w.host.ctl.submitScore(w.host.match('Court 1').id, _s138);
      await w.settle(tester);
      expect(w.host.session, isNull);
      expect(_getCount(w), gets, reason: 'tanpa GET');
      expect(w.host.active, isNotNull);
      w.dispose();
    });

    testWidgets('403 R5 dengan hostKey sama / gen beda → bukan pelepasan, turnamen tetap', (tester) async {
      for (final genOther in [false, true]) {
        final world = CoHostWorld();
        await world.startGaruda();
        await world.host.ctl.close();
        final st = world.fake.state(garudaCode)!;
        if (genOther) {
          st
            ..gen = '0123456789abcdef'
            ..tokenHash = sha256Hex('host-lain');
        } else {
          st.tokenHash = st.tokenHash.substring(0, 8) + 'f' * 56;
        }
        // Takeover slot terakhir tertunda → R5 → 403 → satu GET.
        world.host.c.read(liveSessionProvider.notifier).set(world.host.session!.copyWith(takeover: true));
        await world.settle(tester);
        expect(world.host.session, isNull);
        expect(world.host.c.read(lastFinishedProvider), isNotNull, reason: 'genOther: $genOther');
        expect(world.host.store.loadLastFinished(), isNotNull);
        expect(world.host.c.read(handedOverNoticeProvider), isNull);
        world.dispose();
      }
    });
  });
}
