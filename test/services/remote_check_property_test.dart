import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/core/app_version.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'commit_result_helper.dart';
import 'group_knockout_fixture.dart';
import 'sparing_score_fixture.dart';

/// Properti cek sempit C13 (logic.md §22.5.3, keputusan 169): semua yang bisa ditulis penulis sah mana pun lolos
/// `RemoteCheck.verdict`; hanya payload rusak / turnamen lain / `MAJOR.MINOR` lain / `createdAt` lain yang ditolak.
/// Mutator dijalankan lewat `TournamentController` sungguhan (kode yang sama dengan HP co-host, jebakan 22.13 #11).

final _start = DateTime(2026, 12, 10, 19);

List<Court> _courts(int n, [int minutes = 600]) => [
  for (var i = 1; i <= n; i++) Court(id: 'c$i', name: 'Court $i', colorIndex: i - 1, bookingDurationMinutes: minutes),
];

const _americano = ScoreFormat(ScoringMethod.americano, 21);
const _raceTo6 = ScoreFormat(ScoringMethod.raceTo, 6);
const _garuda = Club(id: 'club-1', name: 'PB Garuda');
const _matcha = Club(id: 'club-2', name: 'Matcha Club');

const _names12 = ['Andi', 'Budi', 'Citra', 'Dewi', 'Eko', 'Fajar', 'Gita', 'Hadi', 'Indra', 'Joko', 'Kiki', 'Lina'];

TournamentConfig _endless(PartnerMode mode) => TournamentConfig(
  sport: SportType.padel,
  mode: mode,
  matchDurationMinutes: 15,
  courts: _courts(2),
  players: [for (final n in _names12) Player(id: n, name: n)],
  format: _americano,
);

TournamentConfig _fixed() => TournamentConfig(
  sport: SportType.padel,
  mode: PartnerMode.fixed,
  matchDurationMinutes: 15,
  courts: _courts(2, 240),
  players: [for (final n in _names12) Player(id: n, name: n)],
  fixedPairs: [for (var i = 0; i < 6; i++) Pair(id: 'F$i', player1Id: _names12[2 * i], player2Id: _names12[2 * i + 1])],
  format: _raceTo6,
);

TournamentConfig _sparingMixed() => TournamentConfig(
  sport: SportType.padel,
  mode: PartnerMode.mixed,
  matchDurationMinutes: 15,
  courts: _courts(2),
  players: [
    for (final n in ['Andi', 'Budi', 'Citra', 'Dewi', 'Eko', 'Fajar']) Player(id: 'g$n', name: n, clubId: _garuda.id),
    for (final n in ['Indra', 'Joko', 'Kiki', 'Lina', 'Maya', 'Nanda']) Player(id: 'm$n', name: n, clubId: _matcha.id),
  ],
  format: _raceTo6,
  clubs: const [_garuda, _matcha],
);

TournamentConfig _sparingFixed() {
  final c = sparingConfig(_raceTo6);
  return c.copyWith(courts: _courts(2, 300));
}

TournamentConfig _gp(List<List<String>> groups) =>
    gkTournament(groups: groups).config.copyWith(courts: _courts(2, 600));

final _fixtures = <String, TournamentConfig Function()>{
  'Mixed': () => _endless(PartnerMode.mixed),
  'Mexicano': () => _endless(PartnerMode.mexicano),
  'Fixed': _fixed,
  'Sparing Fixed': _sparingFixed,
  'Sparing Mixed': _sparingMixed,
  'Group - Playoff 2 grup': () => _gp(g16A),
  'Group - Playoff 3 grup': () => _gp(g16G),
  'Group - Playoff 4 grup': () => _gp(g16B),
};

/// Satu langkah penulis: mengembalikan true kalau mutator menerima (state berubah).
typedef _Move = bool Function(_Ctx c);

class _Ctx {
  final ProviderContainer container;
  final Random rnd;
  DateTime now;
  _Ctx(this.container, this.rnd, this.now);

  TournamentController get ctl => container.read(tournamentProvider.notifier);
  ActiveTournament get state => container.read(tournamentProvider)!;

  T pick<T>(List<T> xs) => xs[rnd.nextInt(xs.length)];

  List<SetScore> setsFor(MatchGame m) {
    final f = state.config.formatFor(m);
    final winner1 = rnd.nextBool();
    final (hi, lo) = switch (f.method) {
      ScoringMethod.raceTo => (f.target, rnd.nextInt(f.target)),
      ScoringMethod.americano => () {
        final a = f.target ~/ 2 + 1 + rnd.nextInt(f.target ~/ 2);
        return (a, f.target - a);
      }(),
      _ => (f.target, 0),
    };
    return [winner1 ? SetScore(side1: hi, side2: lo) : SetScore(side1: lo, side2: hi)];
  }

  List<MatchGame> pending() => [
    for (final m in state.matches)
      if (m.status == MatchStatus.pending && m.isScorable) m,
  ];

  /// Isi semua match yang masih Belum (round terbaru dulu tidak penting).
  void fillAll() {
    for (var guard = 0; guard < 200; guard++) {
      final p = pending();
      if (p.isEmpty) return;
      ctl.submitScore(p.first.id, setsFor(p.first));
    }
  }
}

/// Tiap langkah dipanggil dengan nama mutator-nya; hasil: apakah state berubah.
final _moves = <String, _Move>{
  'submitScore': (c) {
    final p = c.pending();
    if (p.isEmpty) return false;
    final m = c.pick(p);
    c.ctl.submitScore(m.id, c.setsFor(m));
    return true;
  },
  'markWalkover': (c) {
    final p = c.pending();
    if (p.isEmpty) return false;
    final m = c.pick(p);
    c.ctl.markWalkover(
      m.id,
      loserPairId: c.rnd.nextBool() ? m.pair1.id : m.pair2.id,
      reason: c.rnd.nextBool() ? null : c.pick(WoReason.values),
    );
    return true;
  },
  'clearScore': (c) {
    // Hanya sebagian match boleh dikosongkan (17.3: Mixed/Mexicano round terakhir saja), jadi coba semuanya.
    final d = [
      for (final m in c.state.matches)
        if (m.status == MatchStatus.done) m,
    ]..shuffle(c.rnd);
    return d.any((m) => wasSaved(c.ctl.clearScore(m.id)));
  },
  'removeWalkover': (c) {
    final w = [
      for (final m in c.state.matches)
        if (m.status == MatchStatus.wo) m,
    ]..shuffle(c.rnd);
    return w.any((m) => wasSaved(c.ctl.removeWalkover(m.id)));
  },
  'generateNextRound': (c) {
    if (!c.state.config.mode.isEndless) return false;
    final before = c.state.roundCount;
    c.fillAll();
    c.now = c.now.add(const Duration(minutes: 15));
    c.ctl.generateNextRound();
    return c.state.roundCount > before;
  },
  'cancelLastRound': (c) {
    final before = c.state.matches.length;
    c.ctl.cancelLastRound();
    return c.state.matches.length < before;
  },
  'swapPlayer': (c) {
    final s = c.state;
    if (s.config.mode != PartnerMode.mixed || s.config.isSparing) return false;
    final resting = s.restingPlayerIdsByRound[s.roundCount] ?? const [];
    final p = [
      for (final m in s.matchesOfRound(s.roundCount))
        if (m.status == MatchStatus.pending) m,
    ];
    if (resting.isEmpty || p.isEmpty) return false;
    final m = c.pick(p);
    return wasSaved(c.ctl.swapPlayer(
      matchId: m.id,
      outId: c.pick([...m.pair1.playerIds, ...m.pair2.playerIds]),
      inId: c.pick(resting),
    ));
  },
  'createBracket': (c) {
    if (!c.state.config.isGroupKnockout || c.state.hasBracket) return false;
    // Pasangan di depan selalu menang; selisih game dibedakan per grup supaya wildcard 3 grup tidak seri.
    for (final m in [...c.pending()]) {
      final g = c.state.config.groupKnockout!.groups.indexWhere((ids) => ids.contains(m.pair1.id));
      final i1 = c.state.config.groupKnockout!.groups[g].indexOf(m.pair1.id);
      final i2 = c.state.config.groupKnockout!.groups[g].indexOf(m.pair2.id);
      final lose = g + (i1 - i2).abs() - 1;
      final first = i1 < i2;
      c.ctl.submitScore(m.id, [
        first ? SetScore(side1: 6, side2: max(0, lose)) : SetScore(side1: max(0, lose), side2: 6),
      ]);
    }
    return wasSaved(c.ctl.createBracket());
  },
  'setPlayoffFormat': (c) {
    if (!c.state.hasBracket) return false;
    final round = c.pick([KnockoutRound.semifinal, KnockoutRound.finalRound]);
    final before = c.state.config.groupKnockout!.formats[round];
    final next = c.pick([const ScoreFormat(ScoringMethod.raceTo, 4), const ScoreFormat(ScoringMethod.raceTo, 9)]);
    return wasSaved(c.ctl.setPlayoffFormat(round, next)) && c.state.config.groupKnockout!.formats[round] != before;
  },
  'setThirdPlace': (c) {
    if (!c.state.hasBracket) return false;
    final before = c.state.config.groupKnockout!.thirdPlace;
    return wasSaved(c.ctl.setThirdPlace(!before)) && c.state.config.groupKnockout!.thirdPlace != before;
  },
  'addPlayer': (c) {
    final before = c.state.config.players.length;
    final club = c.state.config.isSparing ? c.pick(c.state.config.clubs!).id : null;
    c.ctl.addPlayer('Zed${c.rnd.nextInt(1000000)}', clubId: club);
    return c.state.config.players.length > before;
  },
  'withdrawPlayer': (c) {
    final s = c.state;
    if (s.activePlayers.isEmpty) return false;
    return wasSaved(c.ctl.withdrawPlayer(c.pick(s.activePlayers).id));
  },
  'reinstatePlayer': (c) {
    final w = c.state.withdrawnPlayerIds.toList();
    if (w.isEmpty) return false;
    c.ctl.reinstatePlayer(c.pick(w));
    return c.state.withdrawnPlayerIds.length < w.length;
  },
  'addCourt': (c) {
    final before = c.state.config.courts.length;
    c.ctl.addCourt(name: 'Court Z${c.rnd.nextInt(100)}', colorIndex: c.rnd.nextInt(10), bookingMinutes: 60);
    return c.state.config.courts.length > before;
  },
  'updateCourt': (c) {
    final court = c.pick(c.state.config.courts);
    c.ctl.updateCourt(
      court.copyWith(name: '${court.name}!', bookingDurationMinutes: court.bookingDurationMinutes + 60),
    );
    return c.state.courtById(court.id).name != court.name;
  },
  'removeCourt': (c) => wasSaved(c.ctl.removeCourt(c.pick(c.state.config.courts).id)),
  'resume': (c) {
    final s = c.state;
    if (!s.config.mode.isEndless || !s.canResume(c.now)) return false;
    c.ctl.resume({for (final court in s.config.courts) court.id: 60});
    return true;
  },
  'addRounds': (c) {
    final s = c.state;
    if (s.config.mode != PartnerMode.fixed || s.config.isGroupKnockout) return false;
    c.fillAll();
    final before = c.state.matches.length;
    c.ctl.addRounds({for (final court in c.state.config.courts) court.id: 120});
    return c.state.matches.length > before;
  },
  'finishNow': (c) {
    if (c.state.tournament.isFinished) return false;
    c.ctl.finishNow();
    return true;
  },
};

void main() {
  final effective = <String, int>{};

  ProviderContainer open(_Ctx? ctxRef, DateTime Function() clock) => ProviderContainer(
    overrides: [
      tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
      clockProvider.overrideWithValue(clock),
    ],
  );

  /// Mulai [config], lalu jalankan [steps]; setelah **setiap** langkah payload yang akan ditulis `_commit` diperiksa.
  void run(String fixture, List<String> steps, {required int seed, List<String> prelude = const []}) {
    late _Ctx c;
    final container = open(null, () => c.now);
    addTearDown(container.dispose);
    c = _Ctx(container, Random(seed), _start);
    c.ctl.startIfNeeded(_fixtures[fixture]!());
    final initial = c.state;

    void check(String after) {
      final s = c.state;
      final payload = TournamentCodec.encode(s);
      final v = RemoteCheck.verdict(initial, payload, appVersion);
      expect(v, isA<RemoteOk>(), reason: '$fixture · setelah $after: $v');
      expect(TournamentCodec.encode((v as RemoteOk).decoded), payload, reason: 'decode(encode) harus identik');
    }

    check('mulai');
    for (final name in [...prelude, ...steps]) {
      final changed = _moves[name]!(c);
      if (changed) effective.update(name, (n) => n + 1, ifAbsent: () => 1);
      check(name);
    }
  }

  group('22.5.3 properti: setiap mutator → ok', () {
    for (final fixture in _fixtures.keys) {
      for (final move in _moves.keys) {
        test('$fixture · $move', () {
          // Tiga percobaan dengan isi awal berbeda supaya mutator yang butuh keadaan tertentu ikut tercapai.
          run(fixture, [move], seed: 1);
          run(fixture, [move, move], seed: 2, prelude: ['submitScore', 'submitScore', 'generateNextRound']);
          run(fixture, [move], seed: 3, prelude: ['finishNow']);
        });
      }
    }
  });

  group('22.5.3 properti: urutan acak 1–20 mutator (seed tetap) → ok', () {
    for (final fixture in _fixtures.keys) {
      for (var seed = 1; seed <= 12; seed++) {
        test('$fixture · seed $seed', () {
          final rnd = Random(seed * 7919);
          final names = _moves.keys.toList();
          final length = 1 + rnd.nextInt(20);
          final steps = [for (var i = 0; i < length; i++) names[rnd.nextInt(names.length)]];
          run(fixture, steps, seed: seed);
        });
      }
    }
  });

  group('22.5.3 properti: Group - Playoff dari bagan sampai Final', () {
    for (final fixture in _fixtures.keys.where((f) => f.startsWith('Group'))) {
      test(fixture, () {
        run(fixture, [
          'createBracket',
          'setPlayoffFormat',
          'setThirdPlace',
          'setThirdPlace',
          'setPlayoffFormat',
          'submitScore',
          'clearScore',
          'submitScore',
          'markWalkover',
          'removeWalkover',
          for (var i = 0; i < 6; i++) 'submitScore',
          'setThirdPlace',
          'finishNow',
        ], seed: 5);
      });
    }
  });

  test('cakupan: setiap mutator pernah benar-benar mengubah state di suite ini', () {
    final missing = [
      for (final name in _moves.keys)
        if ((effective[name] ?? 0) == 0) name,
    ];
    expect(missing, isEmpty, reason: 'mutator tak pernah tercapai: $missing');
  });

  group('22.5.3 invalid: 4 jenis, PATCH beda ok', () {
    late ActiveTournament current;
    late String payload;

    setUp(() {
      final container = ProviderContainer(
        overrides: [
          tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
          clockProvider.overrideWithValue(() => _start),
        ],
      );
      addTearDown(container.dispose);
      container.read(tournamentProvider.notifier).startIfNeeded(_endless(PartnerMode.mixed));
      current = container.read(tournamentProvider)!;
      payload = TournamentCodec.encode(current);
    });

    String withVersion(String v) => jsonEncode({...jsonDecode(payload) as Map<String, dynamic>, 'appVersion': v});

    RemoteVerdict verdict(String? p, {String app = appVersion}) => RemoteCheck.verdict(current, p, app);

    test('AC-CH23 19N payload sah = ok', () {
      expect(verdict(payload), isA<RemoteOk>());
    });

    test('AC-CH23 19N rusak: null, kosong, bukan JSON, skema lain, tanpa appVersion', () {
      for (final bad in [null, '', '{', '[]', '{"schema":1}', '{"schema":2}']) {
        expect(verdict(bad), const RemoteInvalid(RemoteInvalidKind.unreadable), reason: '$bad');
      }
      final json = jsonDecode(payload) as Map<String, dynamic>;
      expect(verdict(jsonEncode({...json}..remove('appVersion'))), const RemoteInvalid(RemoteInvalidKind.unreadable));
    });

    test('AC-CH23 19N id turnamen lain', () {
      final other = ActiveTournament(
        tournament: Tournament(
          id: 'turnamen-lain',
          createdAt: current.tournament.createdAt,
          config: current.config,
          matches: current.matches,
        ),
        restingPlayerIdsByRound: current.restingPlayerIdsByRound,
      );
      expect(verdict(TournamentCodec.encode(other)), const RemoteInvalid(RemoteInvalidKind.otherTournament));
      // `tournamentId` eksplisit (klaim serah, tanpa salinan sendiri) mengalahkan id dari `current`.
      expect(RemoteCheck.verdict(null, payload, appVersion, tournamentId: 'turnamen-lain'), isA<RemoteInvalid>());
      expect(RemoteCheck.verdict(null, payload, appVersion, tournamentId: current.tournament.id), isA<RemoteOk>());
    });

    test('AC-CH23 19N app MAJOR.MINOR lain (3.12.0)', () {
      final parts = appVersion.split('.').map(int.parse).toList();
      expect(
        verdict(withVersion('${parts[0]}.${parts[1] + 1}.0')),
        const RemoteInvalid(RemoteInvalidKind.otherVersion),
      );
      expect(
        verdict(withVersion('${parts[0] + 1}.${parts[1]}.0')),
        const RemoteInvalid(RemoteInvalidKind.otherVersion),
      );
      expect(
        verdict(payload, app: '${parts[0]}.${parts[1] + 1}.0'),
        const RemoteInvalid(RemoteInvalidKind.otherVersion),
      );
    });

    test('AC-CH16 19J PATCH beda = ok', () {
      final parts = appVersion.split('.').map(int.parse).toList();
      expect(verdict(withVersion('${parts[0]}.${parts[1]}.${parts[2] + 7}')), isA<RemoteOk>());
      expect(verdict(payload, app: '${parts[0]}.${parts[1]}.${parts[2] + 1}'), isA<RemoteOk>());
    });

    test('AC-CH23 19N createdAt lain', () {
      final other = ActiveTournament(
        tournament: Tournament(
          id: current.tournament.id,
          createdAt: current.tournament.createdAt.add(const Duration(minutes: 1)),
          config: current.config,
          matches: current.matches,
        ),
        restingPlayerIdsByRound: current.restingPlayerIdsByRound,
      );
      expect(verdict(TournamentCodec.encode(other)), const RemoteInvalid(RemoteInvalidKind.otherCreatedAt));
      expect(
        RemoteCheck.verdict(null, TournamentCodec.encode(other), appVersion),
        isA<RemoteOk>(),
        reason: 'tanpa current',
      );
    });

    test('cek sempit, bukan guard isi: pemain, court, isFinished, round berubah semuanya ok (keputusan 169)', () {
      final changed = ActiveTournament(
        tournament: Tournament(
          id: current.tournament.id,
          createdAt: current.tournament.createdAt,
          config: current.config.copyWith(
            players: current.config.players.take(8).toList(),
            courts: [current.config.courts.first],
          ),
          matches: const [],
          isFinished: true,
        ),
      );
      expect(verdict(TournamentCodec.encode(changed)), isA<RemoteOk>());
    });
  });
}
