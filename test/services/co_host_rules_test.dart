import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/services/storage/tournament_store.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/live_relay.dart' show CoHostEntry;

import 'commit_result_helper.dart';
import 'group_knockout_fixture.dart';
import 'player_swap_fixture.dart';

/// Aturan murni Co-host (logic.md §22.4, 22.5.2, 22.8a, 22.12; PRD 19.2 dan contoh 19B–19E, 19P). Data contoh 19.7:
/// R4 Court 2 Citra · Gita vs Dewi · Hadi; id pemain = nama (fixture tukar pemain).

MatchGame _m(int round, int court, (String, String) p1, (String, String) p2, [(int, int)? score]) =>
    swapMatch(round, court, p1, p2, score);

ActiveTournament _a(List<MatchGame> ms) => swapActive(ms);

ConflictOutcome _after(CommitAction a, ActiveTournament latest, [ActiveTournament? base]) =>
    ConflictOutcome.after(a, latest, base ?? latest);

CommitAction _score(MatchGame openedAs) => CommitAction.score(openedAs.id, openedAs);

void main() {
  group('matchUnchanged', () {
    final base = _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'));

    test('sama persis = tak berubah; match hilang = berubah', () {
      expect(matchUnchanged(base, _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'))), isTrue);
      expect(matchUnchanged(base, null), isFalse);
    });

    test('skor, status, WO + alasan, dan tukar pemain = berubah', () {
      final done = _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'), (12, 9));
      expect(matchUnchanged(base, done), isFalse);
      expect(matchUnchanged(done, _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'), (11, 10))), isFalse);
      expect(matchUnchanged(done, base.copyWith(sets: done.sets)), isFalse, reason: 'status beda');
      final wo = base.asWalkover(loserPairId: base.pair1.id, reason: WoReason.injury);
      expect(matchUnchanged(base, wo), isFalse);
      expect(matchUnchanged(wo, base.asWalkover(loserPairId: base.pair1.id, reason: WoReason.absent)), isFalse);
      expect(matchUnchanged(wo, base.asWalkover(loserPairId: base.pair2.id, reason: WoReason.injury)), isFalse);
      expect(matchUnchanged(wo, base.asWalkover(loserPairId: base.pair1.id, reason: WoReason.injury)), isTrue);
      expect(matchUnchanged(base, _m(4, 2, ('Citra', 'Indra'), ('Dewi', 'Hadi'))), isFalse, reason: 'tukar pemain');
    });
  });

  group('ConflictOutcome.after', () {
    test('AC-CH5 19B Court 2 sudah 12–9 di v48: Andi (dasar v47, 11–10) ditolak, matchChanged("Court 2")', () {
      final openedAs = _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'));
      final latest = _a([_m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'), (12, 9))]);
      expect(_after(_score(openedAs), latest), const MatchChanged('Court 2'));
    });

    test('AC-CH6 19C Court 3 masih Belum walau Court 4 berubah (v50): keepOpen', () {
      final openedAs = _m(4, 3, ('Andi', 'Eko'), ('Budi', 'Fajar'));
      final latest = _a([
        _m(4, 3, ('Andi', 'Eko'), ('Budi', 'Fajar')),
        _m(4, 4, ('Joko', 'Indra'), ('Dewi', 'Hadi'), (10, 11)),
      ]);
      expect(_after(_score(openedAs), latest), isA<KeepOpen>());
    });

    test('AC-CH7 19D Rina dan Budi sama-sama Buat R5: yang kalah roundExists(5); round belum ada = retry', () {
      final r4 = [_m(4, 1, ('Andi', 'Eko'), ('Budi', 'Fajar'), (12, 9))];
      final r5 = [..._a(r4).matches, _m(5, 1, ('Andi', 'Citra'), ('Budi', 'Dewi'))];
      expect(_after(const CommitAction.nextRound(5), _a(r5)), const RoundExists(5));
      expect(_after(const CommitAction.nextRound(5), _a(r4)), isA<ConflictRetry>());
      // Round lebih tinggi sudah ada pun berarti R5 ada.
      final r6 = [...r5, _m(6, 1, ('Andi', 'Dewi'), ('Budi', 'Citra'))];
      expect(_after(const CommitAction.nextRound(5), _a(r6)), const RoundExists(5));
    });

    test('AC-CH8 19E Court 1 sudah diisi Budi (v56), Rina dasar v55: matchChanged("Court 1")', () {
      final openedAs = _m(5, 1, ('Andi', 'Eko'), ('Budi', 'Fajar'));
      final latest = _a([_m(5, 1, ('Andi', 'Eko'), ('Budi', 'Fajar'), (12, 9))]);
      expect(_after(_score(openedAs), latest), const MatchChanged('Court 1'));
    });

    test('match hilang (court dihapus / round dibatalkan): label dari openedAs', () {
      final openedAs = _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'));
      final latest = _a([_m(4, 1, ('Andi', 'Eko'), ('Budi', 'Fajar'))]);
      expect(_after(_score(openedAs), latest), const MatchChanged('Court 2'));
    });

    test('court dihapus lewat removeCourt sungguhan: label dari base ("Court 3"), bukan court pertama', () {
      final container = ProviderContainer(
        overrides: [
          tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 10, 19)),
        ],
      );
      addTearDown(container.dispose);
      final base = swapActive([
        _m(4, 1, ('Andi', 'Eko'), ('Budi', 'Fajar')),
        _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi')),
        _m(4, 3, ('Indra', 'Joko'), ('Kiki', 'Lina')),
      ], config: swapConfig(courts: 3));
      container.read(tournamentProvider.notifier).state = base;
      expect(wasSaved(container.read(tournamentProvider.notifier).removeCourt('c3')), isTrue);
      final latest = container.read(tournamentProvider)!;
      expect(latest.matchById('m-r4-3'), isNull);
      expect(latest.courtById('c3').name, 'Court 1', reason: 'courtById jatuh ke court pertama');
      final openedAs = base.matchById('m-r4-3')!;
      expect(_after(_score(openedAs), latest, base), const MatchChanged('Court 3'));
    });

    test('tukar pemain di match yang sama = matchChanged', () {
      final openedAs = _m(4, 2, ('Citra', 'Gita'), ('Dewi', 'Hadi'));
      final latest = _a([_m(4, 2, ('Citra', 'Indra'), ('Dewi', 'Hadi'))]);
      expect(_after(_score(openedAs), latest), const MatchChanged('Court 2'));
    });

    test('match gugur memakai kode UI babak: "SF1" (bukan "PF"/nama court), Final dan Juara 3 apa adanya', () {
      var a = gkTournament();
      for (final g in g16A) {
        for (var i = 0; i < g.length; i++) {
          for (var j = i + 1; j < g.length; j++) {
            a = a.play(g[i], g[j], 6, j - i);
          }
        }
      }
      a = a.bracket(const [
        ['Andi', 'Citra'],
        ['Indra', 'Kiki'],
      ]);
      final sf1 = a.byCode('SF1');
      final sf2 = a.byCode('SF2');
      final fin = a.byCode('F');
      final j3 = a.byCode('J3');
      CommitAction act(MatchGame m) => CommitAction.score(m.id, m);
      // latest = sf1 sudah diisi; openedAs = sf1 kosong
      final latest = a.ko('SF1', 6, 3);
      expect(_after(act(sf1), latest), const MatchChanged('SF1'));
      expect(_after(act(sf2), latest), isA<KeepOpen>());
      expect(_after(act(fin), latest), isA<MatchChanged>(), reason: 'sisi Final terisi pemenang SF1');
      expect((_after(act(fin), latest) as MatchChanged).label, 'Final');
      final both = latest.ko('SF2', 6, 2);
      expect((_after(act(j3), both) as MatchChanged).label, 'Juara 3');
    });

    test('aksi lain (Akhiri, Lanjutkan, Kelola pemain/court, Tambah jam/round, Format playoff) = retry', () {
      final latest = _a([_m(4, 1, ('Andi', 'Eko'), ('Budi', 'Fajar'))]);
      expect(_after(const CommitAction.other(), latest), isA<ConflictRetry>());
    });
  });

  group('CommitResult', () {
    test('sebelas hasil, stale membawa ConflictOutcome', () {
      const all = <CommitResult>[
        CommitResult.saved,
        CommitResult.invalid,
        CommitResult.busy,
        CommitResult.offline,
        CommitResult.tooLarge,
        CommitResult.revoked,
        CommitResult.dead,
        CommitResult.needPin,
        CommitResult.versionMismatch,
        CommitResult.gone,
        CommitResult.stale(ConflictRetry()),
      ];
      expect(all.map((r) => r.runtimeType).toSet(), hasLength(11));
      expect((all.last as CommitStale).outcome, isA<ConflictRetry>());
    });
  });

  group('CoHostRules (PRD 19.2, keputusan 169)', () {
    // Baris demi baris: [aksi, host, co-host].
    const table = <(CoHostAction, bool, bool)>[
      (CoHostAction.score, true, true),
      (CoHostAction.clearScore, true, true),
      (CoHostAction.flipWinner, true, true),
      (CoHostAction.nextRound, true, true),
      (CoHostAction.cancelRound, true, true),
      (CoHostAction.swapPlayer, true, true),
      (CoHostAction.createBracket, true, true),
      (CoHostAction.playoffFormat, true, true),
      (CoHostAction.addRounds, true, true),
      (CoHostAction.managePlayers, true, true),
      (CoHostAction.manageCourts, true, true),
      (CoHostAction.addHours, true, true),
      (CoHostAction.finish, true, true),
      (CoHostAction.resume, true, true),
      (CoHostAction.startNew, true, true),
      (CoHostAction.handOver, true, false),
      (CoHostAction.finishInShare, true, false),
      (CoHostAction.invite, true, false),
      (CoHostAction.stopLive, true, false),
      (CoHostAction.viewLiveLink, true, true),
      (CoHostAction.viewAndShare, true, true),
      (CoHostAction.howItWorks, true, true),
    ];

    test('tabel mencakup setiap aksi tepat sekali', () {
      expect(table.map((r) => r.$1).toSet(), CoHostAction.values.toSet());
      expect(table, hasLength(CoHostAction.values.length));
    });

    for (final (action, host, coHost) in table) {
      test('${action.name}: host $host, co-host $coHost', () {
        expect(CoHostRules.allows(CoHostRole.host, action), host);
        expect(CoHostRules.allows(CoHostRole.coHost, action), coHost);
      });
    }

    test('Hapus & mulai baru: co-host = "Keluar & mulai baru" (hanya memutus HP itu)', () {
      expect(CoHostRules.startNewEffect(CoHostRole.coHost, canHandOver: true), StartNewEffect.leaveOnly);
      expect(CoHostRules.startNewEffect(CoHostRole.coHost, canHandOver: false), StartNewEffect.leaveOnly);
      expect(CoHostRules.startNewEffect(CoHostRole.host, canHandOver: true), StartNewEffect.handOver);
      expect(CoHostRules.startNewEffect(CoHostRole.host, canHandOver: false), StartNewEffect.discardAndRevokeAll);
    });
  });

  group('sameMinor (AC-CH16 19J)', () {
    test('PATCH boleh beda, MAJOR.MINOR harus sama', () {
      expect(sameMinor('3.11.0', '3.11.1'), isTrue);
      expect(sameMinor('3.11.0', '3.12.0'), isFalse);
      expect(sameMinor('3.11.0', '4.11.0'), isFalse);
      expect(sameMinor('3.1.0', '3.11.0'), isFalse, reason: 'bukan prefiks string');
    });

    test('bentuk salah atau null = tidak sama', () {
      expect(sameMinor(null, '3.11.0'), isFalse);
      expect(sameMinor('3.11.0', null), isFalse);
      expect(sameMinor('3.11', '3.11.0'), isFalse);
      expect(sameMinor('3.11.0+30', '3.11.0'), isFalse);
      expect(sameMinor('abc', 'abc'), isFalse);
    });
  });

  group('HandoverRules.rows', () {
    const v = '3.11.0';
    CoHostEntry e(int slot, {String? id, bool dead = false, bool ready = true, String? app = v, bool active = false}) =>
        CoHostEntry(slot: slot, id: id ?? 'AB$slot', dead: dead, ready: ready, app: app, active: active);

    test('AC-CH28 19P Rina terhubung, Budi punya turnamen aktif: Co-host 2 mati "Ada turnamen aktif"', () {
      final rows = HandoverRules.rows([e(1, id: 'RINA'), e(2, id: 'BUDI', active: true)], v);
      expect(rows, [
        const HandoverRow(slot: 1, id: 'RINA'),
        const HandoverRow(slot: 2, id: 'BUDI', disabledReason: 'Ada turnamen aktif'),
      ]);
      expect(rows.map((r) => r.enabled), [true, false]);
    });

    test('app MAJOR.MINOR beda: mati "Versi app beda"; PATCH beda tetap bisa dipilih', () {
      final rows = HandoverRules.rows([e(1, app: '3.12.0'), e(2, app: '3.11.5')], v);
      expect(rows[0].disabledReason, 'Versi app beda');
      expect(rows[1].enabled, isTrue);
    });

    test('aktif lebih dulu dari versi beda', () {
      expect(HandoverRules.rows([e(1, app: '3.12.0', active: true)], v).single.disabledReason, 'Ada turnamen aktif');
    });

    test('dead atau !ready tidak tampil', () {
      expect(HandoverRules.rows([e(1, dead: true), e(2, ready: false)], v), isEmpty);
      expect(HandoverRules.rows([e(1, dead: true, active: true), e(2)], v).map((r) => r.slot), [2]);
    });

    test('urut slot; kosong → kosong; app belum diketahui = tidak bisa dipilih', () {
      expect(HandoverRules.rows([e(2), e(1)], v).map((r) => r.slot), [1, 2]);
      expect(HandoverRules.rows(const [], v), isEmpty);
      expect(HandoverRules.rows([e(1, app: null)], v).single.disabledReason, 'Versi app beda');
    });
  });
}
