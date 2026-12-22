import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'commit_result_helper.dart';
import 'group_knockout_fixture.dart';

/// Gerbang `_commit` mode sendiri (logic.md 22.4, 22.12 "22.4 sinkron") + `adoptRemote`, `adoptArchived` (22.4a),
/// `release` (22.8a).

final _start = DateTime(2026, 12, 13, 19);

TournamentConfig _mixed() => TournamentConfig(
  sport: SportType.padel,
  mode: PartnerMode.mixed,
  matchDurationMinutes: 10,
  courts: const [
    Court(id: 'c1', name: 'Court 1', colorIndex: 0, bookingDurationMinutes: 300),
    Court(id: 'c2', name: 'Court 2', colorIndex: 1, bookingDurationMinutes: 300),
  ],
  players: [for (var i = 0; i < 9; i++) Player(id: 'p$i', name: 'Pemain $i')],
);

TournamentConfig _fixed() => TournamentConfig(
  sport: SportType.padel,
  mode: PartnerMode.fixed,
  matchDurationMinutes: 15,
  courts: const [Court(id: 'c1', name: 'Court 1', colorIndex: 0, bookingDurationMinutes: 240)],
  players: [for (var i = 0; i < 8; i++) Player(id: 'p$i', name: 'Pemain $i')],
  fixedPairs: [for (var i = 0; i < 4; i++) Pair(id: 'pair$i', player1Id: 'p${2 * i}', player2Id: 'p${2 * i + 1}')],
);

const _win = [SetScore(side1: 6, side2: 4)];

/// Mode bersama palsu: setiap tulisan lewat `_commit` gagal keras.
class _SharedThrowing extends SharedSyncController {
  @override
  bool build() => true;

  @override
  Future<CommitResult> commit({
    required ActiveTournament base,
    required ActiveTournament next,
    required CommitAction action,
  }) => throw StateError('lewat _commit');
}

void main() {
  late TournamentStore store;
  late ProviderContainer container;
  late DateTime now;
  TournamentController ctl() => container.read(tournamentProvider.notifier);
  ActiveTournament? read() => container.read(tournamentProvider);

  void open({ActiveTournament? loaded}) {
    store = TournamentStore.memory();
    if (loaded != null) store.saveActive(loaded); // memori: tertulis sinkron
    container = ProviderContainer(
      overrides: [tournamentStoreProvider.overrideWithValue(store), clockProvider.overrideWithValue(() => now)],
    );
  }

  setUp(() => now = _start);
  tearDown(() => container.dispose());

  /// Mutator mode sendiri: `SynchronousFuture`, state sudah berganti sebelum `await`, hasilnya `saved`.
  void expectSaved(Future<CommitResult> Function() mutate, String name) {
    final before = read();
    final f = mutate();
    expect(f, isA<SynchronousFuture<CommitResult>>(), reason: name);
    expect(identical(read(), before), isFalse, reason: '$name: state berubah sebelum await');
    expect(wasSaved(f), isTrue, reason: name);
  }

  void expectInvalid(Future<CommitResult> Function() mutate, String name) {
    final before = read();
    final f = mutate();
    expect(f, isA<SynchronousFuture<CommitResult>>(), reason: name);
    expect(identical(read(), before), isTrue, reason: '$name: state tidak berubah');
    expect(wasSaved(f), isFalse, reason: name);
  }

  test('startIfNeeded tidak lewat _commit (22.4): mode bersama, round 1 Mixed tetap dibuat lokal', () {
    container = ProviderContainer(
      overrides: [
        tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
        clockProvider.overrideWithValue(() => now),
        sharedSyncProvider.overrideWith(_SharedThrowing.new),
      ],
    );
    ctl().startIfNeeded(_mixed());
    expect(read()!.roundCount, 1);
    expect(() => ctl().finishNow(), throwsStateError, reason: 'mutator biasa memang lewat _commit');
  });

  group('22.4 sinkron: mode sendiri', () {
    test('Mixed: skor, WO, Kosongkan, Hapus WO, tukar, round, pemain, court, Akhiri, Lanjutkan', () {
      open();
      ctl().startIfNeeded(_mixed());
      final r1 = read()!.matchesOfRound(1);
      final (a, b) = (r1[0], r1[1]);

      expectSaved(() => ctl().submitScore(a.id, _win), 'submitScore');
      expectSaved(() => ctl().markWalkover(b.id, loserPairId: b.pair1.id), 'markWalkover');
      expectSaved(() => ctl().removeWalkover(b.id), 'removeWalkover');
      expectSaved(() => ctl().clearScore(a.id), 'clearScore');
      // Mode sendiri: cek `openedAs` selalu lolos, juga dengan match yang sudah berubah sejak dibuka.
      expectSaved(() => ctl().submitScore(a.id, _win, openedAs: a.withScore(_win)), 'submitScore openedAs');
      expectSaved(() => ctl().clearScore(a.id, openedAs: a), 'clearScore openedAs');

      final resting = read()!.restingPlayerIdsByRound[1]!.first;
      expectSaved(() => ctl().swapPlayer(matchId: b.id, outId: b.pair1.player1Id, inId: resting), 'swapPlayer');

      for (final m in read()!.matchesOfRound(1)) {
        ctl().submitScore(m.id, _win);
      }
      now = now.add(const Duration(minutes: 10));
      expectSaved(ctl().generateNextRound, 'generateNextRound');
      expectSaved(ctl().cancelLastRound, 'cancelLastRound');

      // addPlayer/reinstatePlayer menjawab `({error, result})` (pesan validasi + hasil commit); state tetap berubah sinkron.
      final beforeAdd = read();
      expect(errorOf(ctl().addPlayer('Zaki')), isNull);
      expect(read()!.config.players.length, beforeAdd!.config.players.length + 1);
      expectSaved(() => ctl().withdrawPlayer('p0'), 'withdrawPlayer');
      final beforeReinstate = read();
      expect(errorOf(ctl().reinstatePlayer('p0')), isNull);
      expect(identical(read(), beforeReinstate), isFalse);

      expectSaved(() => ctl().addCourt(name: 'Court 3', colorIndex: 2, bookingMinutes: 60), 'addCourt');
      final c3 = read()!.config.courts.last;
      expectSaved(() => ctl().updateCourt(c3.copyWith(name: 'Court Tiga')), 'updateCourt');
      expectSaved(() => ctl().removeCourt(c3.id), 'removeCourt');

      expectSaved(ctl().finishNow, 'finishNow');
      expectSaved(() => ctl().resume(const {'c1': 60}), 'resume');
    });

    test('Fixed: Tambah round', () {
      open();
      ctl().startIfNeeded(_fixed());
      for (final m in read()!.matches) {
        ctl().submitScore(m.id, _win);
      }
      expectSaved(() => ctl().addRounds(const {'c1': 60}), 'addRounds');
    });

    test('Group - Playoff: Buat bagan, format babak, juara 3', () {
      open(loaded: groups16G());
      expectSaved(ctl().createBracket, 'createBracket');
      expectSaved(
        () => ctl().setPlayoffFormat(KnockoutRound.semifinal, const ScoreFormat(ScoringMethod.raceTo, 9)),
        'setPlayoffFormat',
      );
      expectSaved(() => ctl().setThirdPlace(false), 'setThirdPlace');
    });

    test('ditolak = invalid sinkron, state tidak berubah; match tidak ada = invalid', () {
      open();
      ctl().startIfNeeded(_mixed());
      expectInvalid(() => ctl().submitScore('tidak-ada', _win), 'submitScore id lain');
      expectInvalid(() => ctl().markWalkover('tidak-ada', loserPairId: 'x'), 'markWalkover id lain');
      expectInvalid(() => ctl().clearScore(read()!.matches.first.id), 'clearScore Belum');
      expectInvalid(ctl().cancelLastRound, 'cancelLastRound R1');
      expectInvalid(ctl().createBracket, 'createBracket bukan Group - Playoff');
      expectInvalid(() => ctl().removeCourt('c1'), 'removeCourt bukan court terakhir');
    });
  });

  test('adoptRemote: state = next, tersimpan, startIfNeeded dengan config hasil adopsi tidak meregenerate', () {
    open();
    ctl().startIfNeeded(_mixed());
    final m = read()!.matches.first;
    final remote = TournamentCodec.decode(
      TournamentCodec.encode(
        read()!.copyWith(
          tournament: read()!.tournament.copyWith(
            matches: [for (final x in read()!.matches) x.id == m.id ? x.withScore(_win) : x],
          ),
        ),
      ),
    )!;
    ctl().adoptRemote(remote);
    expect(identical(read(), remote), isTrue);
    expect(TournamentCodec.encode(store.loadActive()!), TournamentCodec.encode(remote));
    ctl().startIfNeeded(remote.config);
    expect(identical(read(), remote), isTrue);
  });

  group('adoptArchived (22.4a)', () {
    late ActiveTournament archived;

    setUp(() async {
      open();
      ctl().startIfNeeded(_mixed());
      ctl().finishNow();
      archived = read()!;
      await ctl().close();
    });

    ActiveTournament withScore(ActiveTournament a, {required bool finished}) => a.copyWith(
      tournament: a.tournament.copyWith(
        isFinished: finished,
        matches: [
          for (final (i, m) in a.matches.indexed) i == 0 ? m.copyWith(status: MatchStatus.pending).withScore(_win) : m,
        ],
      ),
    );

    test('turnamen masih diakhiri: slot terakhir + simpanannya diganti, slot aktif tidak disentuh', () async {
      final next = withScore(archived, finished: true);
      await ctl().adoptArchived(next);
      expect(identical(container.read(lastFinishedProvider), next), isTrue);
      expect(TournamentCodec.encode(store.loadLastFinished()!), TournamentCodec.encode(next));
      expect(read(), isNull);
      expect(store.loadActive(), isNull);
    });

    test('co-host Lanjutkan (diakhiri → tidak) dan slot aktif kosong: kembali aktif seperti resume(from:)', () async {
      final next = withScore(archived, finished: false);
      await ctl().adoptArchived(next);
      expect(identical(read(), next), isTrue);
      expect(TournamentCodec.encode(store.loadActive()!), TournamentCodec.encode(next));
      // Sama dengan Lanjutkan dari Beranda: slot terakhir dibiarkan.
      expect(identical(container.read(lastFinishedProvider), archived), isTrue);
      expect(TournamentCodec.encode(store.loadLastFinished()!), TournamentCodec.encode(archived));
    });
  });

  group('release (22.8a)', () {
    test('slot aktif: state null, simpanan aktif terhapus, tanpa arsip', () async {
      open();
      ctl().startIfNeeded(_mixed());
      final id = read()!.tournament.id;
      await ctl().release(id);
      expect(read(), isNull);
      expect(store.loadActive(), isNull);
      expect(container.read(lastFinishedProvider), isNull);
      expect(store.loadLastFinished(), isNull);
    });

    test('slot terakhir: dihapus, turnamen aktif lain tidak tersentuh; id lain = tidak ada yang berubah', () async {
      open();
      ctl().startIfNeeded(_mixed());
      ctl().finishNow();
      final old = read()!.tournament.id;
      await ctl().close();
      ctl().startIfNeeded(_fixed());
      final active = read();

      await ctl().release('id-lain');
      expect(container.read(lastFinishedProvider)?.tournament.id, old);
      expect(identical(read(), active), isTrue);

      await ctl().release(old);
      expect(container.read(lastFinishedProvider), isNull);
      expect(store.loadLastFinished(), isNull);
      expect(identical(read(), active), isTrue);
      expect(store.loadActive()?.tournament.id, active!.tournament.id);
    });

    test('setelah Lanjutkan dari Beranda id yang sama ada di dua slot: keduanya dihapus', () async {
      open();
      ctl().startIfNeeded(_mixed());
      ctl().finishNow();
      final last = read()!;
      await ctl().close();
      ctl().resume(const {'c1': 60}, from: last);
      expect(read()!.tournament.id, last.tournament.id);

      await ctl().release(last.tournament.id);
      expect(read(), isNull);
      expect(store.loadActive(), isNull);
      expect(container.read(lastFinishedProvider), isNull);
      expect(store.loadLastFinished(), isNull);
    });
  });
}
