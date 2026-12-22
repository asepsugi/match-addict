import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import '../hifi/screens/schedule_fixture.dart' show LoadedTournament;
import 'co_host_fixture.dart';
import 'group_knockout_fixture.dart';
import 'player_swap_fixture.dart';
import 'score_reset_fixture.dart';
import 'sparing_score_fixture.dart';

/// Skenario lintas HP Co-host (task CH-11, bagian Dart; logic.md 22.12, PRD AC-CH14 dan AC-CH14a 19L). Tiap skenario:
/// aksi yang sama dijalankan (a) di HP co-host (Rina) dalam mode bersama dan (b) di HP host mode sendiri; `encode`
/// keduanya harus sama persis, juga yang sampai di relay dan yang diadopsi HP host.

/// Id court baru dibuat dengan uuid acak per container: samakan sebelum membandingkan.
String _uuid(String s) =>
    s.replaceAllMapped(RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'), (_) => '<uuid>');

String _enc(ActiveTournament a) => _uuid(TournamentCodec.encode(a));

/// Id Hana acak (uuid) per container: samakan sebelum membandingkan.
String _normHana(ActiveTournament a) {
  final id = a.config.players.firstWhere((p) => p.name == 'Hana').id;
  return _uuid(TournamentCodec.encode(a).replaceAll(id, 'ID-HANA'));
}

typedef _Act = FutureOr<void> Function(TournamentController c);

/// HP host mode sendiri di atas [a] (tanpa live): acuan hasil "aksi yang sama di HP host".
Future<String> _soloResult(ActiveTournament a, DateTime now, _Act act, {String Function(String)? norm}) async {
  final container = ProviderContainer(
    overrides: [
      tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
      clockProvider.overrideWithValue(() => now),
      tournamentProvider.overrideWith(() => LoadedTournament(a)),
    ],
  );
  addTearDown(container.dispose);
  await act(container.read(tournamentProvider.notifier));
  final out = _enc(container.read(tournamentProvider)!);
  return (norm ?? (s) => s)(out);
}

/// Dunia bersama di atas [a] (HP host sudah punya [a], live menyala, Rina masuk). Budi ikut kalau [withBudi].
Future<CoHostWorld> _share(WidgetTester tester, ActiveTournament a, DateTime now, {bool withBudi = false}) async {
  final w = CoHostWorld()..now = now;
  w.openHost(overrides: [tournamentProvider.overrideWith(() => LoadedTournament(a))]);
  w.fake.nextCodes.add(garudaCode);
  expect(await w.host.c.read(liveHostProvider.notifier).start(), LiveStartResult.started);
  await w.invite(rinaToken, rinaPin);
  if (withBudi) await w.invite(budiToken, budiPin);
  w.rina = await w.join(rinaToken, rinaPin);
  if (withBudi) w.budi = await w.join(budiToken, budiPin);
  await w.settle(tester);
  expect(w.rina!.view!.status, SyncStatus.live);
  expect(
    TournamentCodec.encode(w.rina!.active!),
    TournamentCodec.encode(a),
    reason: 'Rina memuat data awal apa adanya',
  );
  return w;
}

/// Inti AC-CH14/AC-CH14a: [act] dari Rina = [act] di HP host mode sendiri (`encode` sama persis, juga di relay dan
/// di HP host sesudah satu siklus ambil).
Future<void> _parity(WidgetTester tester, ActiveTournament a, DateTime now, _Act act) async {
  final expected = await _soloResult(a, now, act);
  expect(expected, isNot(TournamentCodec.encode(a)), reason: 'aksinya harus mengubah sesuatu');

  final w = await _share(tester, a, now);
  await act(w.rina!.ctl);
  await w.settle(tester);
  expect(_enc(w.rina!.active!), expected, reason: 'HP Rina');
  expect(_uuid(w.relayPayload), expected, reason: 'relay');
  await w.cycle(tester);
  expect(_enc(w.host.active!), expected, reason: 'HP host mengadopsi');
  expect(w.host.c.read(invalidDataNoticeProvider), 0, reason: 'tanpa toast tidak sah');
  expect(w.host.view!.role, SyncRole.host);
  w.dispose();
}

Future<void> _ok(Future<CommitResult> f, [String? why]) async => expect(await f, CommitResult.saved, reason: why);

/// Tambah jam di Court [id] (Kelola court → detail → +1 jam): booking 60 menit lebih panjang.
Court _plusHour(ActiveTournament a, String id) {
  final c = a.courtById(id);
  return c.copyWith(bookingDurationMinutes: c.bookingDurationMinutes + 60);
}

void main() {
  group('AC-CH14 Kosongkan skor / Hapus WO', () {
    testWidgets('AC-CH14 17A-i Sparing Fixed 13C: Kosongkan skor m12', (tester) async {
      await _parity(tester, fixedSparing(c13), DateTime(2026, 11, 8, 20), (c) => _ok(c.clearScore('m12')));
    });

    testWidgets('AC-CH14 17A-ii Sparing Fixed 13C: Hapus WO m6', (tester) async {
      await _parity(tester, fixedSparing(c13), DateTime(2026, 11, 8, 20), (c) => _ok(c.removeWalkover('m6')));
    });

    testWidgets('AC-CH14 17B Mixed: Kosongkan skor R3 Court 2', (tester) async {
      await _parity(tester, mixed17b(), resetNow, (c) => _ok(c.clearScore('m-r3-2')));
    });

    testWidgets('AC-CH14 17B Mixed: Batalkan R4 (R4 sudah dibuat)', (tester) async {
      final a = mixed17b(matches: [...mixed17bRounds(), ...mixed17bR4()]);
      await _parity(tester, a, resetNow, (c) => _ok(c.cancelLastRound()));
    });

    testWidgets('AC-CH14 17C Mexicano 14A: Kosongkan skor R2 Court 2', (tester) async {
      await _parity(tester, mexicano14a(), resetNow, (c) => _ok(c.clearScore('m-r2-2')));
    });

    testWidgets('AC-CH14 17D Grup + Gugur 20b: Kosongkan skor R1 Court 1', (tester) async {
      final a = gk20b();
      await _parity(tester, a, resetNow, (c) => _ok(c.clearScore(matchAt(a, 1, 1).id)));
    });

    testWidgets('AC-CH14 16A/17D Buat bagan: 12 match grup terisi → bagan dibuat', (tester) async {
      await _parity(tester, groups16E(), resetNow, (c) => _ok(c.createBracket()));
    });

    testWidgets('AC-CH14 17E gugur 16E: Kosongkan skor SF1', (tester) async {
      final a = sf16E();
      await _parity(tester, a, resetNow, (c) => _ok(c.clearScore(a.byCode('SF1').id)));
    });

    testWidgets('AC-CH14 GU11 ubah skor gugur yang membalik pemenang (SF1 6–4 → 4–6)', (tester) async {
      final a = sf16E();
      await _parity(
        tester,
        a,
        resetNow,
        (c) => _ok(c.submitScore(a.byCode('SF1').id, const [SetScore(side1: 4, side2: 6)])),
      );
    });

    testWidgets('AC-CH14 17E Hapus WO SF2 (WO di gugur)', (tester) async {
      final a = groups16E().bracket(q16E).ko('SF1', 6, 4).koWo('SF2', 'Maya');
      await _parity(tester, a, resetNow, (c) => _ok(c.removeWalkover(a.byCode('SF2').id)));
    });

    testWidgets('AC-CH14 15.3 tukar pemain: R3 Court 2 Dewi → Budi (15A)', (tester) async {
      await _parity(
        tester,
        swap15A(),
        swapNow,
        (c) => _ok(c.swapPlayer(matchId: 'm-r3-2', outId: 'Dewi', inId: 'Budi')),
      );
    });
  });

  group('AC-CH14a Kelola pemain, court, jam, round tambahan, format playoff', () {
    testWidgets('AC-CH14a 3.3a Tambah round Fixed (tanpa Atur pasangan) dari co-host', (tester) async {
      final (a, now) = _fixedAllPlayed();
      await _parity(tester, a, now, (c) => _ok(c.addRounds(const {})));
    });

    testWidgets('AC-CH14a 3.3a Tambah round + Atur pasangan Fixed dari co-host', (tester) async {
      final (a, now) = _fixedAllPlayed();
      // Atur pasangan: Pemain 0/1 dan 2/3 bertukar partner (pair8 = P0+P2, pair9 = P1+P3).
      final pairs = [
        const Pair(id: 'pair8', player1Id: 'p0', player2Id: 'p2'),
        const Pair(id: 'pair9', player1Id: 'p1', player2Id: 'p3'),
        ...a.config.fixedPairs!.skip(2),
      ];
      await _parity(tester, a, now, (c) => _ok(c.addRounds(const {'c1': 60}, pairs: pairs)));
    });

    testWidgets('AC-CH14a GU9 Format playoff: QF Race to 4 → 5 dan Juara 3 Tidak ada dari co-host', (tester) async {
      await _parity(
        tester,
        bracket16G(),
        resetNow,
        (c) => _ok(c.setPlayoffFormat(KnockoutRound.quarterfinal, const ScoreFormat(ScoringMethod.raceTo, 5))),
      );
      await _parity(tester, bracket16G(), resetNow, (c) => _ok(c.setThirdPlace(false)));
    });

    testWidgets('AC-CH14a Akhiri lalu Lanjutkan dari co-host (Mixed)', (tester) async {
      await _parity(tester, mixed17b(), resetNow, (c) => _ok(c.finishNow()));
      await _parity(tester, mixed17b(finished: true), resetNow, (c) => _ok(c.resume({'c1': 60})));
    });

    testWidgets('AC-CH14a Kelola pemain: keluarkan dan kembalikan dari co-host', (tester) async {
      await _parity(tester, mixed17b(), resetNow, (c) => _ok(c.withdrawPlayer('Hadi')));
      final withdrawn = swapActive(
        [...mixed17bRounds()],
        config: swapConfig(names: resetNames),
        withdrawn: {'Hadi'},
      );
      await _parity(tester, withdrawn, resetNow, (c) async {
        final r = await c.reinstatePlayer('Hadi');
        expect(r.result, CommitResult.saved);
      });
    });

    testWidgets('AC-CH14a Kelola court: tambah, hapus, Tambah jam (ubah) court dari co-host', (tester) async {
      await _parity(
        tester,
        mixed17b(),
        resetNow,
        (c) => _ok(c.addCourt(name: 'Court 3', colorIndex: 2, bookingMinutes: 60)),
      );
      final withSpare = swapActive(mixed17bRounds(), config: swapConfig(names: resetNames, courts: 3));
      await _parity(tester, withSpare, resetNow, (c) => _ok(c.removeCourt('c3')));
      await _parity(tester, mixed17b(), resetNow, (c) => _ok(c.updateCourt(_plusHour(mixed17b(), 'c2'))));
    });
  });

  group('AC-CH14a 19L co-host mengubah pemain, court, dan jam', () {
    testWidgets('v57 R6 → Rina tambah Hana, Budi Tambah jam C4, Rina Buat R7: sama dengan HP host sendiri', (
      tester,
    ) async {
      final w = CoHostWorld();
      // R1–R2 lengkap lalu R3 (startGaruda); R3–R5 diisi di HP host, jadi R6 berjalan jam 20.15.
      await w.startGaruda();
      for (var r = 3; r <= 5; r++) {
        w.now = w.now.add(const Duration(minutes: 15));
        for (final m in w.host.active!.matchesOfRound(w.host.active!.roundCount)) {
          await _ok(w.host.ctl.submitScore(m.id, const [SetScore(side1: 12, side2: 9)]), 'host R3-5 skor');
        }
        await _ok(w.host.ctl.generateNextRound(), 'host next');
      }
      expect(w.host.active!.roundCount, 6);
      expect(w.now, DateTime(2026, 12, 11, 20, 15));
      await w.settle(tester, const Duration(seconds: 15)); // kiriman live host mode sendiri selesai dulu
      await w.invite(rinaToken, rinaPin);
      await w.invite(budiToken, budiPin);
      w.rina = await w.join(rinaToken, rinaPin);
      w.budi = await w.join(budiToken, budiPin);
      await w.settle(tester);
      final rina = w.rina!, budi = w.budi!;
      expect(TournamentCodec.encode(rina.active!), TournamentCodec.encode(w.host.active!));
      expect(TournamentCodec.encode(budi.active!), TournamentCodec.encode(w.host.active!));
      final base = w.host.active!;
      final rev0 = w.rev;
      final t2020 = DateTime(2026, 12, 11, 20, 20);
      final t2025 = DateTime(2026, 12, 11, 20, 25);
      final t2040 = DateTime(2026, 12, 11, 20, 40);

      // Acuan: HP host (Andi) mode sendiri melakukan ketiga aksi itu (jam digeser dengan closure).
      var soloNow = w.now;
      final solo = ProviderContainer(
        overrides: [
          tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
          clockProvider.overrideWithValue(() => soloNow),
          tournamentProvider.overrideWith(() => LoadedTournament(base)),
        ],
      );
      addTearDown(solo.dispose);
      final sc = solo.read(tournamentProvider.notifier);
      soloNow = t2020;
      expect((await sc.addPlayer('Hana')).result, CommitResult.saved);
      soloNow = t2025;
      await _ok(sc.updateCourt(_plusHour(solo.read(tournamentProvider)!, 'c4')), 'solo Tambah jam');
      soloNow = t2040;
      for (final m in solo.read(tournamentProvider)!.matchesOfRound(6)) {
        await _ok(sc.submitScore(m.id, const [SetScore(side1: 12, side2: 9)]), 'solo skor');
      }
      final soloMid = _normHana(solo.read(tournamentProvider)!);
      await _ok(sc.generateNextRound(), 'solo next');
      final soloActive = solo.read(tournamentProvider)!;

      // Co-host: Rina menambah Hana (Pemain 17), Budi Tambah jam Court 4, Rina mengisi R6 dan Buat R7.
      w.now = t2020;
      expect((await rina.ctl.addPlayer('Hana')).result, CommitResult.saved);
      await w.cycle(tester);
      expect(budi.active!.config.players, hasLength(17), reason: 'Pemain (17) di semua HP');
      expect(w.host.active!.config.players, hasLength(17));
      w.now = t2025;
      await _ok(budi.ctl.updateCourt(_plusHour(budi.active!, 'c4')), 'budi Tambah jam');
      await w.cycle(tester);
      expect(rina.active!.config.courts.firstWhere((c) => c.id == 'c4').bookingDurationMinutes, 240);
      w.now = t2040;
      for (final m in rina.active!.matchesOfRound(6)) {
        await _ok(rina.ctl.submitScore(m.id, const [SetScore(side1: 12, side2: 9)]), 'rina skor');
      }
      // Sebelum R7: Hana, Tambah jam, dan skor R6 sama persis dengan HP host sendiri.
      expect(_normHana(rina.active!), soloMid, reason: 'sebelum R7: HP Rina = HP host sendiri');
      await _ok(rina.ctl.generateNextRound(), 'rina next');
      expect(w.rev, rev0 + 2 + 4 + 1, reason: 'Hana, Tambah jam, 4 skor R6, R7');
      await w.cycle(tester);

      // R7 memakai undian acak (`Random()` tak berbenih + urutan id, id Hana uuid acak): isi R7 sama persis hanya antar
      // HP yang memuat versi relay yang sama; dengan HP host sendiri yang dibandingkan aturannya (lihat di bawah).
      final expected = TournamentCodec.encode(rina.active!);
      expect(TournamentCodec.encode(budi.active!), expected, reason: 'HP Budi');
      expect(TournamentCodec.encode(w.host.active!), expected, reason: 'HP Andi memuat v60 tanpa aksi');
      expect(w.relayPayload, expected, reason: 'relay v60');
      expect(w.host.c.read(invalidDataNoticeProvider), 0, reason: 'tanpa toast');
      expect(w.host.view!.role, SyncRole.host);
      expect(w.host.view!.status, SyncStatus.live);

      // Hana diprioritaskan di R7 (pemain telat, aturan 2.7.0 sama dengan HP host).
      final hana = w.host.active!.config.players.firstWhere((p) => p.name == 'Hana').id;
      final r7 = w.host.active!.matchesOfRound(7);
      expect(r7.any((m) => m.pair1.contains(hana) || m.pair2.contains(hana)), isTrue, reason: 'Hana main di R7');
      // Aturan pemain telat yang sama dengan HP host sendiri: Hana juga main di R7 versi HP host, jumlah match sama.
      final soloHana = soloActive.config.players.firstWhere((p) => p.name == 'Hana').id;
      final soloR7 = soloActive.matchesOfRound(7);
      expect(soloR7.any((m) => m.pair1.contains(soloHana) || m.pair2.contains(soloHana)), isTrue);
      expect(soloR7.length, r7.length);
      expect(soloActive.restingPlayerIdsByRound[7]!.length, w.host.active!.restingPlayerIdsByRound[7]!.length);
      expect(w.host.active!.config.courts.firstWhere((c) => c.id == 'c4').bookingDurationMinutes, 240);
      w.dispose();
    });
  });
}

/// 3.3a: Fixed 8 pasangan (16 pemain), 2 court × 4 jam, 15 menit, semua 14 round terisi 6–4; jam 210 menit sejak mulai
/// (sisa 30 menit, cukup R15–R16). Dibuat lewat controller host mode sendiri.
(ActiveTournament, DateTime) _fixedAllPlayed() {
  final start = DateTime(2026, 11, 3, 19);
  final players = [for (var i = 0; i < 16; i++) Player(id: 'p$i', name: 'Pemain $i')];
  final config = TournamentConfig(
    sport: SportType.padel,
    mode: PartnerMode.fixed,
    matchDurationMinutes: 15,
    courts: const [
      Court(id: 'c1', name: 'Court 1', colorIndex: 0, bookingDurationMinutes: 240),
      Court(id: 'c2', name: 'Court 2', colorIndex: 1, bookingDurationMinutes: 240),
    ],
    players: players,
    fixedPairs: [for (var i = 0; i < 8; i++) Pair(id: 'pair$i', player1Id: 'p${2 * i}', player2Id: 'p${2 * i + 1}')],
  );
  final container = ProviderContainer(
    overrides: [
      tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
      clockProvider.overrideWithValue(() => start),
    ],
  );
  final c = container.read(tournamentProvider.notifier)..startIfNeeded(config);
  for (final m in container.read(tournamentProvider)!.matches) {
    c.submitScore(m.id, const [SetScore(side1: 6, side2: 4)]);
  }
  final a = container.read(tournamentProvider)!;
  container.dispose();
  return (a, start.add(const Duration(minutes: 210)));
}

/// SF1 dan SF2 berskor (17E), sama dengan `sf16E` di score_reset_test.
ActiveTournament sf16E() => groups16E().bracket(q16E).ko('SF1', 6, 4).ko('SF2', 4, 6);
