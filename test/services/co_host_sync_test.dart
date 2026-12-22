import 'dart:convert';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/core/app_version.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/live_view_controller.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/sha256.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'co_host_fixture.dart';

/// `SharedSyncController` (logic.md 22.5): ambil, adopsi + cek sempit, kirim bersyarat, bentrok, offline, `gen`.
/// Nama test = ID PRD (22.12). Jam palsu lewat `testWidgets` (`tester.pump`), jam app dan relay = `world.now`.

const _s129 = [SetScore(side1: 12, side2: 9)];
const _s1110 = [SetScore(side1: 11, side2: 10)];
const _s138 = [SetScore(side1: 13, side2: 8)];
const _s147 = [SetScore(side1: 14, side2: 7)];
const _s1011 = [SetScore(side1: 10, side2: 11)];

/// `SetScore` tanpa `==`: dibandingkan per sisi.
List<(int, int)> _sd(List<SetScore> sets) => [for (final s in sets) (s.side1, s.side2)];

int _puts(CoHostWorld w) => w.fake.log.where((l) => l.startsWith('PUT')).length;
int _gets(CoHostWorld w) => w.fake.log.where((l) => l.startsWith('GET')).length;

/// Payload relay diubah di tingkat JSON (19N: hanya mungkin lewat bug / link yang disalahgunakan).
String _edit(String payload, void Function(Map<String, dynamic> doc) change) {
  final doc = jsonDecode(payload) as Map<String, dynamic>;
  change(doc);
  return jsonEncode(doc);
}

/// Mencatat kait pelepasan (CH-6) dan klaim (CH-13).
class _Hooks extends SharedSyncController {
  static final hostKeys = <String>[];
  static final handovers = <int>[];

  @override
  Future<void> onHostKeyChanged(LiveEnvelope envelope) async => hostKeys.add(envelope.hostKey);

  @override
  Future<void> onHandover(LiveEnvelope envelope, int slot) async => handovers.add(slot);
}

/// Kait klaim yang gagal keras (sinkron).
class _ThrowingHandover extends SharedSyncController {
  static var calls = 0;

  @override
  Future<void> onHandover(LiveEnvelope envelope, int slot) {
    calls++;
    throw StateError('kait klaim gagal');
  }
}

/// Payload tidak sah (19N `createdAt` lain).
String _badCreatedAt(String p) => _edit(p, (d) => d['tournament']['createdAt'] = '2026-12-10T19:00:00.000');

void main() {
  late CoHostWorld w;
  setUp(() => w = CoHostWorld());

  testWidgets('AC-CH1 mode sendiri: tanpa GET dari host, mutator sinkron, sync diam', (tester) async {
    await w.startGaruda();
    await w.settle(tester, const Duration(minutes: 1));
    final m = w.host.match('Court 2');
    final f = w.host.ctl.submitScore(m.id, _s129);
    expect(f, isA<SynchronousFuture<CommitResult>>());
    expect(_sd(w.host.match('Court 2').sets), _sd(_s129));
    await w.settle(tester, const Duration(minutes: 1));
    expect(_gets(w), 0);
    expect(w.host.c.read(sharedSyncProvider), isFalse);
    expect(w.host.view, isNull);
    expect(_sd(w.fake.latest(garudaCode)!.matchById(m.id)!.sets), _sd(_s129), reason: 'R5 tanpa syarat seperti 3.10');
    w.dispose();
  });

  testWidgets('AC-CH4 19A: skor + R4 dari Rina tampil di host dan penonton ≤ 1 siklus, Hive host = versi terakhir', (
    tester,
  ) async {
    await w.startShared(tester, withBudi: false);
    final rina = w.rina!;
    final viewer = ProviderContainer(
      overrides: [
        liveCodeProvider.overrideWithValue(garudaCode),
        clockProvider.overrideWithValue(() => w.now),
        liveRelayProvider.overrideWithValue(w.setup),
      ],
    );
    viewer.listen(liveViewProvider, (_, __) {});
    await w.settle(tester);
    expect(rina.active!.roundCount, 3);
    final putsBefore = _puts(w);
    final rev = w.rev;

    w.now = DateTime(2026, 12, 11, 19, 48);
    expect(await rina.ctl.submitScore(rina.match('Court 2').id, _s129), CommitResult.saved);
    expect(await rina.ctl.submitScore(rina.match('Court 3').id, _s1110), CommitResult.saved);
    expect(await rina.ctl.submitScore(rina.match('Court 4').id, _s138), CommitResult.saved);
    w.now = DateTime(2026, 12, 11, 19, 55);
    expect(await rina.ctl.submitScore(rina.match('Court 1').id, _s147), CommitResult.saved);
    expect(await rina.ctl.generateNextRound(), CommitResult.saved);
    expect(w.rev, rev + 5);
    expect(rina.active!.roundCount, 4);

    await w.cycle(tester);
    expect(w.host.active!.roundCount, 4);
    expect(TournamentCodec.encode(w.host.active!), w.relayPayload);
    expect(TournamentCodec.encode(w.host.store.loadActive()!), w.relayPayload, reason: 'Hive host = v45');
    expect(viewer.read(liveViewProvider)!.active!.roundCount, 4);
    // Host di mode bersama tidak mengirim (payload sudah di relay); "Terkirim" = `at` amplop.
    expect(_puts(w), putsBefore + 5);
    expect(w.host.c.read(liveHostProvider)!.sentAt, DateTime.fromMillisecondsSinceEpoch(w.fake.state(garudaCode)!.at));
    expect(w.host.view!.role, SyncRole.host);
    expect(rina.view!.status, SyncStatus.live);
    viewer.dispose();
    w.dispose();
  });

  testWidgets('AC-CH5 19B: host dasar lama ditolak → matchChanged("Court 2"), Court 2 tetap 12–9', (tester) async {
    await w.startShared(tester);
    final c2 = w.host.match('Court 2');
    expect(await w.rina!.ctl.submitScore(c2.id, _s129), CommitResult.saved);
    final rev = w.rev;

    final r = await w.host.ctl.submitScore(c2.id, _s1110, openedAs: c2);
    expect((r as CommitStale).outcome, const MatchChanged('Court 2'));
    expect(_sd(w.host.match('Court 2').sets), _sd(_s129));
    expect(w.rev, rev, reason: 'tidak ada tulisan baru');
    expect(_sd(w.fake.latest(garudaCode)!.matchById(c2.id)!.sets), _sd(_s129));
    w.dispose();
  });

  testWidgets('AC-CH5 19B-poll: host sudah mengadopsi saat Input Skor terbuka → tanpa PUT, matchChanged', (
    tester,
  ) async {
    await w.startShared(tester);
    final opened = w.host.match('Court 2');
    expect(await w.rina!.ctl.submitScore(opened.id, _s129), CommitResult.saved);
    await w.cycle(tester);
    expect(_sd(w.host.match('Court 2').sets), _sd(_s129));
    final puts = _puts(w);

    final r = await w.host.ctl.submitScore(opened.id, _s1110, openedAs: opened);
    expect((r as CommitStale).outcome, const MatchChanged('Court 2'));
    expect(_puts(w), puts);
    expect(_sd(w.host.match('Court 2').sets), _sd(_s129));
    w.dispose();
  });

  testWidgets('AC-CH6 19C: match lain berubah → keepOpen, ketuk lagi tersimpan; C3 13–8, C4 10–11', (tester) async {
    await w.startShared(tester);
    final c3 = w.host.match('Court 3');
    final c4 = w.host.match('Court 4');
    expect(await w.budi!.ctl.submitScore(c4.id, _s1011), CommitResult.saved);

    final first = await w.host.ctl.submitScore(c3.id, _s138, openedAs: c3);
    expect((first as CommitStale).outcome, isA<KeepOpen>());
    expect(w.host.match('Court 3').status, MatchStatus.pending);
    expect(_sd(w.host.match('Court 4').sets), _sd(_s1011), reason: 'data terbaru sudah dimuat');

    final rev = w.rev;
    expect(await w.host.ctl.submitScore(c3.id, _s138, openedAs: c3), CommitResult.saved);
    expect(w.rev, rev + 1);
    final latest = w.fake.latest(garudaCode)!;
    expect(_sd(latest.matchById(c3.id)!.sets), _sd(_s138));
    expect(_sd(latest.matchById(c4.id)!.sets), _sd(_s1011));
    expect(TournamentCodec.encode(w.host.active!), w.relayPayload);
    w.dispose();
  });

  testWidgets('AC-CH7 19D: Rina & Budi Buat round dari versi sama → satu round, yang kalah roundExists', (
    tester,
  ) async {
    await w.startShared(tester);
    final rina = w.rina!;
    for (final m in rina.active!.matchesOfRound(3)) {
      expect(await rina.ctl.submitScore(m.id, _s129), CommitResult.saved);
    }
    await w.cycle(tester);
    expect(w.budi!.active!.isRoundComplete(3), isTrue);
    final rev = w.rev;

    expect(await rina.ctl.generateNextRound(), CommitResult.saved);
    final lost = await w.budi!.ctl.generateNextRound();
    expect((lost as CommitStale).outcome, const RoundExists(4));
    expect(w.rev, rev + 1, reason: 'satu R4');
    final latest = w.fake.latest(garudaCode)!;
    expect(latest.roundCount, 4);
    expect(latest.matchesOfRound(4).length, 4);
    expect(TournamentCodec.encode(w.budi!.active!), w.relayPayload, reason: 'Budi pindah ke R4 yang ada');
    w.dispose();
  });

  testWidgets('AC-CH8 19E: Rina tanpa sinyal → offline setelah 10 dtk, state tetap, tag Offline, lalu pola 19B', (
    tester,
  ) async {
    await w.startShared(tester);
    final rina = w.rina!;
    final opened = rina.match('Court 1');
    rina.net.mode = NetMode.stall;
    w.now = DateTime(2026, 12, 11, 20, 10);

    CommitResult? result;
    rina.ctl.submitScore(opened.id, _s129, openedAs: opened).then((r) => result = r);
    await w.settle(tester);
    // I-CH2: satu commit sekaligus.
    expect(await rina.ctl.submitScore(rina.match('Court 2').id, _s129), CommitResult.busy);
    await w.settle(tester, const Duration(seconds: 9));
    expect(result, isNull, reason: 'belum 10 detik');
    await w.settle(tester, const Duration(seconds: 1));
    expect(result, CommitResult.offline);
    expect(rina.match('Court 1').status, MatchStatus.pending, reason: 'tidak ada perubahan yang tampil lalu hilang');

    expect(rina.view!.offline, isFalse, reason: 'gagal kirim tidak dihitung');
    for (var i = 0; i < 4; i++) {
      await w.cycle(tester);
    }
    expect(rina.view!.offline, isTrue);
    expect(rina.view!.lastOk, garudaStart.add(const Duration(minutes: 30)));

    // 20.11 Budi menyimpan Court 1; 20.12 Rina online (satu ambil) lalu ketuk Simpan lagi dengan isian lama.
    expect(await w.budi!.ctl.submitScore(opened.id, _s129), CommitResult.saved);
    rina.net.mode = NetMode.online;
    await w.cycle(tester);
    expect(rina.view!.offline, isFalse);
    final puts = _puts(w);
    final again = await rina.ctl.submitScore(opened.id, _s129, openedAs: opened);
    expect((again as CommitStale).outcome, const MatchChanged('Court 1'));
    expect(_puts(w), puts);
    w.dispose();
  });

  testWidgets('AC-CH8 timeout-landed: PUT sampai, balasan hilang → ulang isian sama = 412 byte-sama → saved', (
    tester,
  ) async {
    await w.startShared(tester);
    final rina = w.rina!;
    final opened = rina.match('Court 2');
    rina.net.mode = NetMode.dropPutResponse;
    CommitResult? result;
    rina.ctl.submitScore(opened.id, _s129, openedAs: opened).then((r) => result = r);
    await w.settle(tester, SharedSyncController.timeout);
    expect(result, CommitResult.offline);
    final landed = w.rev;
    expect(_sd(w.fake.latest(garudaCode)!.matchById(opened.id)!.sets), _sd(_s129), reason: 'relay sudah menerima');
    expect(rina.match('Court 2').status, MatchStatus.pending);

    rina.net.mode = NetMode.online;
    expect(await rina.ctl.submitScore(opened.id, _s129, openedAs: opened), CommitResult.saved);
    expect(w.rev, landed, reason: 'tanpa tulisan kedua');
    expect(_sd(rina.match('Court 2').sets), _sd(_s129));
    // Batas 15 detik `LiveRelay` atas permintaan yang balasannya hilang ikut habis.
    await w.settle(tester, const Duration(seconds: 10));
    w.dispose();
  });

  testWidgets('AC-CH12 lanjut-slot-terakhir: setelah Selesai host tetap mengambil; Rina Lanjutkan → aktif lagi', (
    tester,
  ) async {
    await w.startShared(tester);
    final id = w.host.active!.tournament.id;
    expect(await w.rina!.ctl.finishNow(), CommitResult.saved);
    await w.cycle(tester);
    expect(w.host.active!.tournament.isFinished, isTrue);
    expect(w.host.session!.coHosts.length, 2, reason: 'Akhiri tidak mencabut (keputusan 169)');

    await w.host.ctl.close();
    expect(w.host.active, isNull);
    expect(w.host.c.read(lastFinishedProvider)!.tournament.id, id);
    final gets = _gets(w);
    await w.cycle(tester);
    expect(_gets(w), greaterThan(gets), reason: 'sync host tetap jalan di slot terakhir');
    expect(w.host.view!.role, SyncRole.host);

    w.now = DateTime(2026, 12, 11, 22, 1);
    expect(await w.rina!.ctl.resume({'c1': 60, 'c2': 60}), CommitResult.saved);
    await w.cycle(tester);
    final back = w.host.active!;
    expect(back.tournament.id, id);
    expect(back.tournament.isFinished, isFalse);
    expect(TournamentCodec.encode(back), w.relayPayload);
    expect(TournamentCodec.encode(w.host.store.loadActive()!), w.relayPayload);

    // Sesudahnya adopsi kembali ke slot aktif.
    expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 3').id, _s138), CommitResult.saved);
    await w.cycle(tester);
    expect(TournamentCodec.encode(w.host.active!), w.relayPayload);
    w.dispose();
  });

  testWidgets('AC-CH12 slot terakhir: adopsi ke lastFinished + Hive, slot aktif tidak disentuh', (tester) async {
    await w.startShared(tester);
    // Selesai di Bagikan tanpa Akhiri: turnamen pindah ke slot terakhir, co-host tetap mengubahnya.
    await w.host.ctl.close();
    expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 3').id, _s138), CommitResult.saved);
    await w.cycle(tester);
    expect(w.host.active, isNull);
    expect(TournamentCodec.encode(w.host.c.read(lastFinishedProvider)!), w.relayPayload);
    expect(TournamentCodec.encode(w.host.store.loadLastFinished()!), w.relayPayload);
    expect(w.host.store.loadActive(), isNull);
    w.dispose();
  });

  testWidgets('AC-CH15: host ditutup, Rina 3 skor; dibuka online → diadopsi + Hive; offline → salinan lokal', (
    tester,
  ) async {
    await w.startShared(tester);
    final store = w.host.store;
    w.drop(w.host);
    final rina = w.rina!;
    for (final court in ['Court 1', 'Court 2', 'Court 3']) {
      expect(await rina.ctl.submitScore(rina.match(court).id, _s129), CommitResult.saved);
    }

    w.openHost(store: store);
    await w.settle(tester);
    expect(TournamentCodec.encode(w.host.active!), w.relayPayload);
    expect(TournamentCodec.encode(store.loadActive()!), w.relayPayload);
    expect(w.host.view!.role, SyncRole.host);

    w.drop(w.host);
    expect(await rina.ctl.submitScore(rina.match('Court 4').id, _s129), CommitResult.saved);
    w.openHost(store: store, net: NetMode.offline);
    await w.settle(tester);
    expect(w.host.match('Court 4').status, MatchStatus.pending, reason: 'salinan lokal terakhir');
    await w.cycle(tester);
    expect(w.host.view!.offline, isTrue);
    final r = await w.host.ctl.submitScore(w.host.match('Court 4').id, _s138);
    expect(r, CommitResult.offline);
    expect(w.host.match('Court 4').status, MatchStatus.pending);
    w.dispose();
  });

  testWidgets('AC-CH16 19J: MAJOR.MINOR beda → versionMismatch; PATCH beda → bisa; R7 409 version', (tester) async {
    // Versi relatif ke `appVersion` (host) supaya test tidak patah tiap rilis.
    final parts = appVersion.split('.').map(int.parse).toList();
    final otherMinor = '${parts[0]}.${parts[1] + 1}.0';
    final otherPatch = '${parts[0]}.${parts[1]}.${parts[2] + 1}';
    await w.startShared(tester, rinaVersion: otherMinor, budiVersion: otherPatch);
    expect(w.rina!.view!.status, SyncStatus.versionMismatch);
    expect(w.rina!.view!.hostApp, appVersion);
    expect(w.budi!.view!.status, SyncStatus.live);
    expect(await w.budi!.ctl.submitScore(w.budi!.match('Court 1').id, _s129), CommitResult.saved);

    // Host menulis dari app MINOR lain: tulisan co-host ditolak relay.
    final s = w.host.session!;
    final ok = await w.setup.write(
      garudaCode,
      s.token,
      _edit(w.relayPayload, (d) => d['appVersion'] = otherMinor),
      ifMatch: w.rev,
    );
    expect(ok, isA<LiveOk>());
    final r = await w.budi!.ctl.submitScore(w.budi!.match('Court 2').id, _s129);
    expect(r, CommitResult.versionMismatch);
    expect(w.budi!.view!.status, SyncStatus.versionMismatch);
    w.dispose();
  });

  testWidgets('AC-CH17: payload > 256 KB → tooLarge, tanpa coba ulang berkala', (tester) async {
    await w.startShared(tester);
    w.fake.tooLarge = true;
    final puts = _puts(w);
    expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 1').id, _s129), CommitResult.tooLarge);
    expect(await w.host.ctl.submitScore(w.host.match('Court 2').id, _s129), CommitResult.tooLarge);
    await w.settle(tester, const Duration(minutes: 2));
    expect(_puts(w), puts + 2);
    expect(w.rina!.match('Court 1').status, MatchStatus.pending);
    expect(w.host.match('Court 2').status, MatchStatus.pending);
    w.dispose();
  });

  group('AC-CH23 19N', () {
    final kinds = <String, String Function(String payload)>{
      'createdAt lain': (p) => _edit(p, (d) => d['tournament']['createdAt'] = '2026-12-10T19:00:00.000'),
      'id lain': (p) => _edit(p, (d) => d['tournament']['id'] = 'turnamen-lain'),
      'app 3.12.0': (p) => _edit(p, (d) => d['appVersion'] = '3.12.0'),
      'rusak': (_) => '{"schema":2,"tournament":{}}',
      // SEC-3 lewat relay: lewat batas 22.5.4 = rusak.
      'nama pemain 1001 unit': (p) => _edit(p, (d) => d['tournament']['config']['players'][0]['name'] = 'a' * 1001),
      '33 pemain aktif': (p) => _edit(p, (d) {
        final players = d['tournament']['config']['players'] as List;
        for (var i = 0; i < 17; i++) {
          players.add({'id': 'x$i', 'name': 'Tamu $i'});
        }
      }),
    };
    for (final kind in kinds.entries) {
      testWidgets('${kind.key}: host tetap v80, mode sendiri, toast, R5 menimpa relay, co-host revoked', (
        tester,
      ) async {
        await w.startShared(tester);
        expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 1').id, _s129), CommitResult.saved);
        await w.cycle(tester);
        final v80 = w.host.active!;
        final v80Raw = TournamentCodec.encode(v80);
        expect(v80Raw, w.relayPayload);

        w.fake.hostSends(garudaCode, kind.value(w.relayPayload));
        final v81 = w.rev;
        await w.cycle(tester);
        expect(identical(w.host.active, v80), isTrue);
        expect(TournamentCodec.encode(w.host.store.loadActive()!), v80Raw, reason: 'Hive tanpa v81');
        expect(w.host.session!.coHosts, isEmpty);
        expect(w.host.c.read(sharedSyncProvider), isFalse);
        expect(w.host.c.read(invalidDataNoticeProvider), 1);
        expect(w.rev, v81 + 1, reason: 'R5: v82 = isi v80');
        expect(w.relayPayload, v80Raw);
        expect(w.fake.state(garudaCode)!.cohosts, isEmpty);

        await w.cycle(tester);
        expect(w.rina!.view!.status, SyncStatus.revoked);
        expect(w.budi!.view!.status, SyncStatus.revoked);
        expect(
          await w.rina!.ctl.submitScore(w.rina!.match('Court 2').id, _s129),
          CommitResult.revoked,
          reason: 'baca saja',
        );
        // Host mode sendiri: kiriman tanpa syarat seperti 3.10.
        expect(w.host.ctl.submitScore(w.host.match('Court 2').id, _s138), isA<SynchronousFuture<CommitResult>>());
        w.dispose();
      });
    }

    testWidgets('sah: 3 pemain keluar dan Akhiri dari Rina dimuat seperti biasa', (tester) async {
      await w.startShared(tester);
      final rina = w.rina!;
      for (final id in ['p13', 'p14', 'p15']) {
        expect(await rina.ctl.withdrawPlayer(id), CommitResult.saved);
      }
      expect(await rina.ctl.finishNow(), CommitResult.saved);
      await w.cycle(tester);
      expect(w.host.active!.withdrawnPlayerIds, {'p13', 'p14', 'p15'});
      expect(w.host.active!.tournament.isFinished, isTrue);
      expect(w.host.session!.coHosts.length, 2);
      expect(w.host.c.read(invalidDataNoticeProvider), 0);
      w.dispose();
    });
  });

  testWidgets('gen: DO dibuat ulang dengan kode sama → host sesi null (turnamen tetap), Rina gone', (tester) async {
    await w.startShared(tester);
    final before = w.host.active!;
    w.fake.recreate(garudaCode, TournamentCodec.encode(before));
    await w.cycle(tester);
    expect(w.host.session, isNull);
    expect(w.host.store.loadLive(), isNull);
    expect(identical(w.host.active, before), isTrue, reason: 'bukan pelepasan, bukan adopsi');
    expect(w.host.c.read(sharedSyncProvider), isFalse);
    expect(w.rina!.view!.status, SyncStatus.gone);
    final gets = _gets(w);
    await w.cycle(tester);
    expect(_gets(w), gets, reason: 'keduanya berhenti mengambil');
    w.dispose();
  });

  testWidgets('gen: sesi lama tanpa gen menyimpan gen amplop pertama', (tester) async {
    await w.startShared(tester, withBudi: false);
    final gen = w.fake.state(garudaCode)!.gen;
    expect(gen, isNotNull);
    final store = w.host.store;
    w.drop(w.host);
    // Sesi tersimpan tanpa `gen` (live dimulai app yang belum menyimpannya).
    final s = store.loadLive()!;
    await store.saveLive(
      LiveSession(tournamentId: s.tournamentId, code: s.code, token: s.token, sentAt: s.sentAt, coHosts: s.coHosts),
    );
    w.openHost(store: store);
    await w.settle(tester);
    expect(w.host.session!.gen, gen);
    expect(store.loadLive()!.gen, gen);
    w.dispose();
  });

  testWidgets(
    'kait: hostKey lain → onHostKeyChanged tanpa adopsi; handover.slot sendiri → onHandover sekali per meta',
    (tester) async {
      _Hooks.hostKeys.clear();
      _Hooks.handovers.clear();
      await w.startShared(
        tester,
        hostOverrides: [sharedSyncProvider.overrideWith(_Hooks.new)],
        rinaOverrides: [sharedSyncProvider.overrideWith(_Hooks.new)],
      );
      final st = w.fake.state(garudaCode)!;
      st.handover = (slot: 1, until: w.now.add(const Duration(seconds: 20)).millisecondsSinceEpoch);
      st.meta++;
      await w.cycle(tester);
      expect(_Hooks.handovers, [1]);
      await w.cycle(tester);
      expect(_Hooks.handovers, [1], reason: 'meta sama: tidak diklaim ulang');

      final before = w.host.active!;
      st.tokenHash = sha256Hex('host-baru');
      expect(await w.budi!.ctl.submitScore(w.budi!.match('Court 1').id, _s129), CommitResult.saved);
      await w.cycle(tester);
      expect(_Hooks.hostKeys, [st.hostKey]);
      expect(identical(w.host.active, before), isTrue, reason: 'bukan host lagi: tidak mengadopsi');

      // 403 saat kirim: satu GET, lalu kait yang sama.
      final r = await w.host.ctl.submitScore(before.matchesOfRound(3).last.id, _s138);
      expect(r, CommitResult.gone);
      expect(_Hooks.hostKeys.length, 2);
      w.dispose();
    },
  );

  testWidgets('becomeHost: Rina jadi host di tempat, rev dipertahankan → tulisan pertama saved tanpa GET', (
    tester,
  ) async {
    await w.startShared(tester);
    final rina = w.rina!;
    // Hasil klaim R17 (alur klaim = CH-13): kunci host berganti, slot Rina hilang, `rev` tetap.
    final token = sha256Hex('token-rina');
    final st = w.fake.state(garudaCode)!;
    st
      ..tokenHash = sha256Hex(token)
      ..cohosts.removeWhere((c) => c.slot == 1)
      ..meta += 1;
    rina.sync.becomeHost(
      LiveSession(
        tournamentId: rina.active!.tournament.id,
        code: garudaCode,
        token: token,
        coHosts: [CoHostRef(slot: 2, id: budiToken.substring(0, 4))],
      ),
    );
    expect(rina.session!.gen, st.gen, reason: '`gen` dari memori tab');
    expect(rina.c.read(sharedSyncProvider), isTrue, reason: 'Budi tetap co-host: mode bersama');
    expect(rina.view!.role, SyncRole.host);

    final (puts, gets, rev) = (_puts(w), _gets(w), w.rev);
    final r = await rina.ctl.submitScore(rina.match('Court 1').id, _s129);
    expect(r, CommitResult.saved);
    expect(_puts(w), puts + 1);
    expect(_gets(w), gets, reason: '`rev` dipertahankan: tanpa ambil dasar (22.5.2 langkah 2)');
    expect(w.rev, rev + 1);
    expect(w.fake.state(garudaCode)!.by, 0, reason: 'ditulis dengan token host');
    w.dispose();
  });

  testWidgets('403 → GET menemukan data tidak sah → stale(keepOpen) + mode sendiri (keputusan review CH-5 (a))', (
    tester,
  ) async {
    await w.startShared(tester);
    final opened = w.host.match('Court 2');
    final st = w.fake.state(garudaCode)!;
    // Token host ditolak (403) dengan `hostKey` sama, dan payload relay tidak sah.
    st.tokenHash = st.tokenHash.substring(0, 8) + 'f' * 56;
    w.fake.hostSends(garudaCode, _badCreatedAt(w.relayPayload));
    final r = await w.host.ctl.submitScore(opened.id, _s138, openedAs: opened);
    expect((r as CommitStale).outcome, isA<KeepOpen>());
    expect(w.host.session!.coHosts, isEmpty);
    expect(w.host.c.read(invalidDataNoticeProvider), 1);
    expect(w.host.match('Court 2').status, MatchStatus.pending);
    // Ulangan tersimpan lokal (mode sendiri).
    expect(w.host.ctl.submitScore(opened.id, _s138, openedAs: opened), isA<SynchronousFuture<CommitResult>>());
    expect(_sd(w.host.match('Court 2').sets), _sd(_s138));
    w.dispose();
  });

  testWidgets('403 dengan gen + hostKey sama, data sah → sesi null, gone, turnamen tetap', (tester) async {
    await w.startShared(tester);
    final before = w.host.active!;
    final st = w.fake.state(garudaCode)!;
    st.tokenHash = st.tokenHash.substring(0, 8) + 'f' * 56;
    expect(await w.host.ctl.submitScore(w.host.match('Court 2').id, _s138), CommitResult.gone);
    expect(w.host.session, isNull);
    expect(identical(w.host.active, before), isTrue);
    w.dispose();
  });

  testWidgets('AC-CH23 19N lewat 412: tulisan host bertemu data tidak sah → stale, mode sendiri, R5', (tester) async {
    await w.startShared(tester);
    final v80Raw = TournamentCodec.encode(w.host.active!);
    w.fake.hostSends(garudaCode, _badCreatedAt(w.relayPayload));
    final opened = w.host.match('Court 3');
    final r = await w.host.ctl.submitScore(opened.id, _s138, openedAs: opened);
    expect((r as CommitStale).outcome, isA<KeepOpen>());
    await w.settle(tester);
    expect(w.host.session!.coHosts, isEmpty);
    expect(w.host.c.read(invalidDataNoticeProvider), 1);
    expect(w.relayPayload, v80Raw, reason: 'R5 menimpa dengan salinan host');
    w.dispose();
  });

  testWidgets('AC-CH23 19N slot terakhir: takeover R5 = salinan slot terakhir, lastFinished + Hive tidak berubah', (
    tester,
  ) async {
    await w.startShared(tester);
    await w.host.ctl.close();
    final last = w.host.c.read(lastFinishedProvider)!;
    final lastRaw = TournamentCodec.encode(w.host.store.loadLastFinished()!);
    w.fake.hostSends(garudaCode, _badCreatedAt(w.relayPayload));
    final v81 = w.rev;
    await w.cycle(tester);
    expect(identical(w.host.c.read(lastFinishedProvider), last), isTrue);
    expect(TournamentCodec.encode(w.host.store.loadLastFinished()!), lastRaw);
    expect(w.host.session!.coHosts, isEmpty);
    expect(w.host.c.read(invalidDataNoticeProvider), 1);
    // Takeover slot terakhir (22.4a): R5 dengan salinan slot terakhir, lalu kunci `takeover` terhapus.
    expect(w.rev, v81 + 1, reason: 'v82 = isi slot terakhir host');
    expect(w.relayPayload, lastRaw);
    expect(w.host.session!.takeover, isFalse);
    expect(w.host.store.loadLive()!.takeover, isFalse);
    w.dispose();
  });

  testWidgets('security #1: sesi tanpa gen + hostKey lain → seperti 404, bukan pelepasan', (tester) async {
    _Hooks.hostKeys.clear();
    await w.startShared(tester, withBudi: false);
    final store = w.host.store;
    final before = TournamentCodec.encode(w.host.active!);
    w.drop(w.host);
    final s = store.loadLive()!;
    await store.saveLive(
      LiveSession(tournamentId: s.tournamentId, code: s.code, token: s.token, sentAt: s.sentAt, coHosts: s.coHosts),
    );
    w.fake.state(garudaCode)!.tokenHash = sha256Hex('host-lain');
    w.openHost(store: store, overrides: [sharedSyncProvider.overrideWith(_Hooks.new)]);
    await w.settle(tester);
    expect(_Hooks.hostKeys, isEmpty);
    expect(w.host.session, isNull);
    expect(store.loadLive(), isNull);
    expect(TournamentCodec.encode(w.host.active!), before, reason: 'turnamen tetap');
    w.dispose();
  });

  testWidgets('security #2: co-host amplop pertama gen null, lalu gen lain → gone', (tester) async {
    await w.startGaruda();
    await w.invite(rinaToken, rinaPin);
    final st = w.fake.state(garudaCode)!;
    st.gen = null;
    w.rina = await w.join(rinaToken, rinaPin);
    await w.settle(tester);
    expect(w.rina!.view!.status, SyncStatus.live);
    expect(w.rina!.active, isNotNull);
    st
      ..gen = '0123456789abcdef'
      ..meta += 1;
    await w.cycle(tester);
    expect(w.rina!.view!.status, SyncStatus.gone);
    w.dispose();
  });

  testWidgets('security #4: `at` di luar rentang DateTime → 502 = gagal ambil, tanpa crash', (tester) async {
    await w.startShared(tester, withBudi: false);
    w.fake.state(garudaCode)!
      ..at = 8640000000000001
      ..meta += 1;
    await w.cycle(tester);
    await w.cycle(tester);
    expect(w.host.view!.offline, isTrue);
    expect(w.rina!.view!.offline, isTrue);
    w.dispose();
  });

  testWidgets('security #5: kait klaim melempar → ditelan, sync tetap jalan', (tester) async {
    _ThrowingHandover.calls = 0;
    await w.startShared(tester, rinaOverrides: [sharedSyncProvider.overrideWith(_ThrowingHandover.new)]);
    final st = w.fake.state(garudaCode)!;
    st
      ..handover = (slot: 1, until: w.now.add(const Duration(seconds: 20)).millisecondsSinceEpoch)
      ..meta += 1;
    await w.cycle(tester);
    expect(_ThrowingHandover.calls, 1);
    expect(await w.budi!.ctl.submitScore(w.budi!.match('Court 1').id, _s129), CommitResult.saved);
    await w.cycle(tester);
    expect(_sd(w.rina!.match('Court 1').sets), _sd(_s129));
    expect(w.rina!.view!.offline, isFalse);
    w.dispose();
  });

  testWidgets('security #3: peran co-host tidak pernah jatuh ke mode sendiri (covers selalu true)', (tester) async {
    await w.startShared(tester, withBudi: false);
    expect(w.rina!.sync.covers('turnamen-lain'), isTrue);
    expect(w.rina!.c.read(sharedSyncProvider), isTrue);
    expect(w.host.sync.covers('turnamen-lain'), isFalse);
    expect(w.host.sync.covers(w.host.active!.tournament.id), isTrue);
    // Co-host dicabut: mutator tetap lewat relay (ditolak), state tidak berubah.
    await w.setup.revoke(garudaCode, w.host.session!.token, 1);
    final before = w.rina!.active;
    expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 1').id, _s129), CommitResult.revoked);
    expect(identical(w.rina!.active, before), isTrue);
    w.dispose();
  });

  testWidgets('22.5.3 decode: amplop rusak tidak diadopsi, tanpa crash, tanpa tulis Hive; 2 gagal → offline', (
    tester,
  ) async {
    await w.startShared(tester, withBudi: false);
    final before = w.host.active!;
    final saved = TournamentCodec.encode(w.host.store.loadActive()!);
    expect(await w.rina!.ctl.submitScore(w.rina!.match('Court 1').id, _s129), CommitResult.saved);
    final st = w.fake.state(garudaCode)!;
    final gen = st.gen;
    st.gen = 'bukan-hex'; // amplop gagal langkah 1 → 502 = gagal ambil, bukan data tidak sah
    await w.cycle(tester);
    await w.cycle(tester);
    expect(identical(w.host.active, before), isTrue);
    expect(TournamentCodec.encode(w.host.store.loadActive()!), saved);
    expect(w.host.view!.offline, isTrue);
    expect(w.host.session!.coHosts, isNotEmpty, reason: 'relay rusak tidak mencabut co-host');
    expect(w.host.c.read(invalidDataNoticeProvider), 0);
    st.gen = gen;
    await w.cycle(tester);
    expect(w.host.view!.offline, isFalse);
    expect(TournamentCodec.encode(w.host.active!), w.relayPayload);
    w.dispose();
  });

  testWidgets('status co-host: dicabut (R10), link mati, sesi tab habis 24 jam, live hilang', (tester) async {
    await w.startShared(tester);
    final rina = w.rina!;
    final budi = w.budi!;
    final s = w.host.session!;

    // AC-CH10: Budi dicabut → revoked ≤ 1 ambil, Rina tetap bisa.
    await w.setup.revoke(garudaCode, s.token, 2);
    await w.cycle(tester);
    expect(budi.view!.status, SyncStatus.revoked);
    expect(await budi.ctl.submitScore(budi.match('Court 1').id, _s129), CommitResult.revoked);
    expect(await rina.ctl.submitScore(rina.match('Court 1').id, _s129), CommitResult.saved);
    await w.cycle(tester);
    expect(_sd(budi.match('Court 1').sets), _sd(_s129), reason: 'tetap mengambil sebagai penonton');
    expect(w.host.session!.coHosts.map((c) => c.slot), [1]);

    // Sesi tab lewat 24 jam → needPin.
    w.now = w.now.add(const Duration(hours: 24, minutes: 1));
    expect(await rina.ctl.submitScore(rina.match('Court 2').id, _s129), CommitResult.needPin);

    // Link mati (PIN salah 5 kali) → dead; host menyimpan `dead`.
    w.fake.state(garudaCode)!.cohosts.single
      ..dead = true
      ..sess = [];
    w.fake.state(garudaCode)!.meta++;
    await w.cycle(tester);
    expect(rina.view!.status, SyncStatus.dead);
    expect(w.host.session!.coHosts.single.dead, isTrue);
    expect(w.host.c.read(sharedSyncProvider), isTrue, reason: 'entri "Link mati" tetap mode bersama');

    // Live hilang (R12/3 hari) → co-host gone, host sesi null.
    w.fake.lives.remove(garudaCode);
    await w.cycle(tester);
    expect(rina.view!.status, SyncStatus.gone);
    expect(w.host.session, isNull);
    expect(w.host.c.read(sharedSyncProvider), isFalse);
    w.dispose();
  });

  test('security #4: LiveEnvelope dan jawaban write menolak `at` di luar 0..8,64·10¹⁵', () async {
    Map<String, dynamic> env(Object at) => {
      'rev': 2,
      'payload': '{}',
      'meta': 0,
      'gen': null,
      'cohosts': <Object>[],
      'hostApp': null,
      'hostKey': '0123abcd',
      'by': 0,
      'at': at,
    };
    expect(LiveEnvelope.decode(env(8640000000000000)).at, 8640000000000000);
    for (final bad in [-1, 8640000000000001]) {
      expect(() => LiveEnvelope.decode(env(bad)), throwsA(isA<LiveRelayException>()));
    }
    for (final at in [-1, 8640000000000001]) {
      final relay = LiveRelay(
        base: Uri.parse('https://relay.test'),
        client: MockClient((_) async => http.Response(jsonEncode({'rev': 3, 'at': at}), 200)),
      );
      await expectLater(
        relay.write(garudaCode, 'a' * 64, '{}', ifMatch: 2),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 502)),
      );
    }
  });

  test('CoHostCredential: bearer T.S dan id publik', () {
    const c = CoHostCredential(code: garudaCode, token: rinaToken, session: 'ABCDEFGHJKMNPQRSTUVW');
    expect(c.bearer, '$rinaToken.ABCDEFGHJKMNPQRSTUVW');
    expect(c.id, '4HTW');
    expect(TournamentStore.memory().loadLive(), isNull);
  });
}
