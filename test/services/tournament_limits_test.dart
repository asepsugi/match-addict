import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/core/theme/mabar_theme.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/pairing/player_name_parser.dart';
import 'package:match_addict/services/schedule/round_robin_generator.dart';
import 'package:match_addict/services/schedule/sparing_fixed_generator.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_limits.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import '../hifi/screens/schedule_fixture.dart';
import 'sparing_score_fixture.dart';
import 'commit_result_helper.dart';

/// Batas ukuran turnamen (logic.md 22.5.4, SEC-3): tiap baris tabel tepat di batas `ok`, batas + 1 null, dan
/// `canEncode` sama dengan `decode`.
final _created = DateTime(2026, 11, 24, 19);

List<Player> _players(int n) => [for (var i = 0; i < n; i++) Player(id: 'p$i', name: 'Pemain $i')];
const _pair1 = Pair(id: 'a', player1Id: 'p0', player2Id: 'p1');
const _pair2 = Pair(id: 'b', player1Id: 'p2', player2Id: 'p3');

MatchGame _match(int round, int number, {String court = 'c1'}) => MatchGame(
  id: 'm$round-$number',
  roundNumber: round,
  matchNumberInRound: number,
  courtId: court,
  pair1: _pair1,
  pair2: _pair2,
);

/// Mixed kecil yang sah; tiap parameter menggeser satu dimensi tabel.
ActiveTournament _build({
  int players = 4,
  int withdrawn = 0,
  int courts = 1,
  int matchesInRound = 1,
  int round = 1,
  String? name,
  String playerName = 'Pemain',
  String courtName = 'Court 1',
  int duration = 15,
  int booking = 120,
  int start = 0,
}) {
  final all = _players(players);
  return ActiveTournament(
    tournament: Tournament(
      id: 't',
      createdAt: _created,
      config: TournamentConfig(
        sport: SportType.padel,
        mode: PartnerMode.mixed,
        matchDurationMinutes: duration,
        courts: [
          for (var i = 0; i < courts; i++)
            Court(
              id: 'c${i + 1}',
              name: i == 0 ? courtName : 'Court ${i + 1}',
              colorIndex: i % 10,
              bookingDurationMinutes: booking,
              startMinute: start,
            ),
        ],
        players: [
          Player(id: all.first.id, name: playerName),
          ...all.skip(1),
        ],
        name: name,
      ),
      matches: [for (var i = 1; i <= matchesInRound; i++) _match(round, i)],
    ),
    withdrawnPlayerIds: {for (var i = 0; i < withdrawn; i++) 'p${players - 1 - i}'},
  );
}

Map<String, dynamic> _json(ActiveTournament a) => jsonDecode(TournamentCodec.encode(a)) as Map<String, dynamic>;
Map<String, dynamic> _config(Map<String, dynamic> j) => j['tournament']['config'] as Map<String, dynamic>;

/// Baris tabel: [model] membangun turnamen dengan nilai dimensi `v`; [patch] menulis nilai yang sama ke JSON sah
/// (karena `encode` menolak yang lewat batas, payload lewat batas hanya bisa dibuat dari JSON).
class _Row {
  final String name;
  final int limit;
  final ActiveTournament Function(int v) model;
  final void Function(Map<String, dynamic> j, int v) patch;
  const _Row(this.name, this.limit, this.model, this.patch);
}

void _setPlayers(Map<String, dynamic> j, int total, int withdrawn) {
  _config(j)['players'] = [
    for (var i = 0; i < total; i++) {'id': 'p$i', 'name': 'Pemain $i'},
  ];
  j['withdrawn'] = [for (var i = 0; i < withdrawn; i++) 'p${total - 1 - i}'];
}

final _rows = <_Row>[
  _Row('pemain aktif', 32, (v) => _build(players: v), (j, v) => _setPlayers(j, v, 0)),
  _Row('pemain total (aktif 32, sisanya keluar)', 128, (v) => _build(players: v, withdrawn: v - 32), (j, v) {
    _setPlayers(j, v, v - 32);
  }),
  _Row('court', 10, (v) => _build(courts: v), (j, v) {
    _config(j)['courts'] = [
      for (var i = 0; i < v; i++)
        {'id': 'c${i + 1}', 'name': 'Court ${i + 1}', 'colorIndex': 0, 'bookingDurationMinutes': 60},
    ];
  }),
  _Row('match per round', 16, (v) => _build(matchesInRound: v), (j, v) {
    final matches = j['tournament']['matches'] as List;
    for (var i = matches.length + 1; i <= v; i++) {
      matches.add({...(matches.first as Map<String, dynamic>), 'id': 'x$i', 'matchNumberInRound': i});
    }
  }),
  _Row('nama turnamen (unit UTF-16)', 1000, (v) => _build(name: 'x' * v), (j, v) => _config(j)['name'] = 'x' * v),
  _Row('nama pemain', 1000, (v) => _build(playerName: 'x' * v), (j, v) {
    (_config(j)['players'] as List).first['name'] = 'x' * v;
  }),
  _Row('nama court', 1000, (v) => _build(courtName: 'x' * v), (j, v) {
    (_config(j)['courts'] as List).first['name'] = 'x' * v;
  }),
  _Row('booking per court (menit)', 525600, (v) => _build(booking: v), (j, v) {
    (_config(j)['courts'] as List).first['bookingDurationMinutes'] = v;
  }),
  _Row('startMinute per court', 52560000, (v) => _build(start: v), (j, v) {
    (_config(j)['courts'] as List).first['startMinute'] = v;
  }),
  _Row('matchDurationMinutes maks', 1440, (v) => _build(duration: v), (j, v) => _config(j)['matchDurationMinutes'] = v),
  _Row('roundNumber maks', 1000, (v) => _build(round: v), (j, v) {
    (j['tournament']['matches'] as List).first['roundNumber'] = v;
  }),
];

void main() {
  group('SEC-3 batas: tiap baris tabel 22.5.4', () {
    for (final row in _rows) {
      test('${row.name}: ${row.limit} ok, ${row.limit + 1} null, canEncode sama', () {
        final base = _build();
        final at = row.model(row.limit);
        expect(TournamentCodec.canEncode(at), isTrue, reason: 'canEncode di batas');
        final back = TournamentCodec.decode(TournamentCodec.encode(at));
        expect(back, isNotNull, reason: 'decode(encode) di batas');
        expect(TournamentCodec.encode(back!), TournamentCodec.encode(at));

        final over = row.model(row.limit + 1);
        expect(TournamentCodec.canEncode(over), isFalse, reason: 'canEncode batas + 1');
        expect(() => TournamentCodec.encode(over), throwsA(isA<UnreadableTournamentError>()));
        final j = _json(base);
        row.patch(j, row.limit);
        expect(TournamentCodec.decode(jsonEncode(j)), isNotNull, reason: 'payload di batas');
        row.patch(j, row.limit + 1);
        expect(TournamentCodec.decode(jsonEncode(j)), isNull, reason: 'payload batas + 1');
      });
    }

    test('booking −1 dan startMinute −1 null; 0 ok', () {
      expect(TournamentCodec.canEncode(_build(booking: 0)), isTrue);
      expect(TournamentCodec.canEncode(_build(booking: -1)), isFalse);
      expect(TournamentCodec.canEncode(_build(start: 0)), isTrue);
      expect(TournamentCodec.canEncode(_build(start: -1)), isFalse);
      final j = _json(_build());
      (_config(j)['courts'] as List).first['bookingDurationMinutes'] = -1;
      expect(TournamentCodec.decode(jsonEncode(j)), isNull);
      (_config(j)['courts'] as List).first['bookingDurationMinutes'] = 60;
      (_config(j)['courts'] as List).first['startMinute'] = -1;
      expect(TournamentCodec.decode(jsonEncode(j)), isNull);
    });

    test('startMinute 52.560.000 dan booking 525.600 sekaligus ok (tanpa batas gabungan)', () {
      final a = _build(start: 52560000, booking: 525600);
      expect(TournamentCodec.canEncode(a), isTrue);
      expect(TournamentCodec.decode(TournamentCodec.encode(a)), isNotNull);
    });

    test('matchDurationMinutes 0 / −5 / 1441 null, 1 dan 1440 ok', () {
      for (final d in [0, -5, 1441]) {
        expect(TournamentCodec.canEncode(_build(duration: d)), isFalse, reason: '$d');
        final j = _json(_build());
        _config(j)['matchDurationMinutes'] = d;
        expect(TournamentCodec.decode(jsonEncode(j)), isNull, reason: '$d');
      }
      for (final d in [1, 1440]) {
        expect(TournamentCodec.decode(TournamentCodec.encode(_build(duration: d))), isNotNull, reason: '$d');
      }
    });

    test('nama klub 1000 ok / 1001 null (decode dan canEncode)', () {
      final base = fixedSparing(const []);
      String withClub(int n) {
        final j = _json(base);
        (_config(j)['clubs'] as List).first['name'] = 'k' * n;
        return jsonEncode(j);
      }

      expect(TournamentCodec.decode(withClub(1000)), isNotNull);
      expect(TournamentCodec.decode(withClub(1001)), isNull);
      final config = base.config;
      final over = base.copyWith(
        tournament: base.tournament.copyWith(
          config: TournamentConfig(
            sport: config.sport,
            mode: config.mode,
            matchDurationMinutes: config.matchDurationMinutes,
            courts: config.courts,
            players: config.players,
            fixedPairs: config.fixedPairs,
            format: config.format,
            clubs: [
              Club(id: config.clubs!.first.id, name: 'k' * 1001),
              config.clubs!.last,
            ],
          ),
        ),
      );
      expect(TournamentCodec.canEncode(over), isFalse);
    });

    test('payload jahat S4 lama (sisi klub tertukar) tetap null, dan batas tidak melonggarkannya', () {
      final j = _json(fixedSparing(const []));
      final m = (j['tournament']['matches'] as List).first as Map<String, dynamic>;
      final first = m['pair1'];
      m['pair1'] = m['pair2'];
      m['pair2'] = first;
      expect(TournamentCodec.decode(jsonEncode(j)), isNull);
    });
  });

  group('SEC-3 data sah (penulis sah tidak tertolak)', () {
    test('nama turnamen 40 × 🎾 (80 unit) lolos, round trip sama', () {
      final a = _build(name: '🎾' * 40);
      expect(a.config.name!.length, 80);
      expect(TournamentCodec.canEncode(a), isTrue);
      expect(TournamentCodec.decode(TournamentCodec.encode(a))!.config.name, a.config.name);
    });

    test('nama turnamen 40 × 👨🏻‍👩🏻‍👧🏻‍👦🏻 (760 unit) lolos', () {
      final name = '👨🏻‍👩🏻‍👧🏻‍👦🏻' * 40;
      expect(name.length, 760);
      final a = _build(name: name);
      expect(TournamentCodec.canEncode(a), isTrue);
      expect(TournamentCodec.decode(TournamentCodec.encode(a))!.config.name, name);
    });

    test('nama pemain 200 karakter (simpanan ≤ 3.10) lolos decode', () {
      final a = _build(playerName: 'n' * 200);
      expect(TournamentCodec.decode(TournamentCodec.encode(a))!.config.players.first.name, 'n' * 200);
    });

    test('Lanjutkan pada turnamen berumur 2 tahun (jam diinjeksi) lolos canEncode, startMinute 1.052.640', () {
      final old = _build(booking: 120);
      final now = DateTime(2028, 11, 24, 19);
      final container = ProviderContainer(
        overrides: [
          tournamentProvider.overrideWith(() => LoadedTournament(old)),
          clockProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(container.dispose);
      container.read(tournamentProvider.notifier).resume({'c1': 120}, from: old);
      final resumed = container.read(tournamentProvider)!;
      expect(resumed.config.courts.single.startMinute, 1052640);
      expect(resumed.config.courts.single.bookingDurationMinutes, 120);
      expect(TournamentCodec.canEncode(resumed), isTrue);
      expect(TournamentCodec.decode(TournamentCodec.encode(resumed)), isNotNull);
    });
  });

  group('SEC-3 penjaga penulis', () {
    test('clip memotong di batas dan tidak membelah pasangan surrogate', () {
      expect(TournamentLimits.clip('abc', 5), 'abc');
      expect(TournamentLimits.clip('abcdef', 3), 'abc');
      expect(TournamentLimits.clip('🎾🎾', 2), '🎾');
      expect(TournamentLimits.clip('a🎾', 2), 'a');
      expect(TournamentLimits.clip('🎾', 1), '');
      expect(TournamentLimits.clip('x' * 1500, TournamentLimits.maxNameUnits).length, 1000);
    });

    test('parser tempel memotong nama pemain di 100 unit', () {
      final names = PlayerNameParser.parse('${'n' * 300}\nAndi').names;
      expect(names.first.length, Player.maxNameLength);
      expect(names.last, 'Andi');
    });

    test('Tambah pemain tidak bekerja di 64 pemain total; di bawahnya tetap jalan', () {
      final c64 = ProviderContainer(
        overrides: [
          tournamentProvider.overrideWith(() => LoadedTournament(_build(players: 64, withdrawn: 40))),
          clockProvider.overrideWithValue(() => _created),
          tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
        ],
      );
      addTearDown(c64.dispose);
      expect(errorOf(c64.read(tournamentProvider.notifier).addPlayer('Baru')), isNull);
      expect(c64.read(tournamentProvider)!.config.players.length, 64);

      final c63 = ProviderContainer(
        overrides: [
          tournamentProvider.overrideWith(() => LoadedTournament(_build(players: 63, withdrawn: 40))),
          clockProvider.overrideWithValue(() => _created),
          tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
        ],
      );
      addTearDown(c63.dispose);
      expect(errorOf(c63.read(tournamentProvider.notifier).addPlayer('Baru')), isNull);
      expect(c63.read(tournamentProvider)!.config.players.length, 64);
    });
  });

  group('SEC-3 bentuk isi (review security 2026-12-13)', () {
    ActiveTournament fixedWith({int players = 32, required List<Pair> pairs}) {
      final base = _build().tournament;
      return ActiveTournament(
        tournament: base.copyWith(
          config: TournamentConfig(
            sport: SportType.padel,
            mode: PartnerMode.fixed,
            matchDurationMinutes: 15,
            courts: base.config.courts,
            players: _players(players),
            fixedPairs: pairs,
          ),
          matches: const [],
        ),
      );
    }

    List<Pair> pairsOf(int n) => [
      for (var i = 0; i < n; i++) Pair(id: 'q$i', player1Id: 'p${2 * i}', player2Id: 'p${2 * i + 1}'),
    ];

    // Model untuk canEncode, JSON sah yang ditambal untuk decode: lewat batas hanya bisa dibuat dari JSON.
    void expectBoth(ActiveTournament model, void Function(Map<String, dynamic>) patch, {required bool ok}) {
      expect(TournamentCodec.canEncode(model), ok);
      final j = _json(_build());
      patch(j);
      expect(TournamentCodec.decode(jsonEncode(j)) != null, ok);
    }

    void setPairs(Map<String, dynamic> j, int players, List<Pair> pairs) {
      _setPlayers(j, players, 0);
      _config(j)['fixedPairs'] = [
        for (final p in pairs) {'id': p.id, 'player1Id': p.player1Id, 'player2Id': p.player2Id},
      ];
    }

    test('fixedPairs: 16 pasangan dari 32 pemain ok, 17 pasangan null', () {
      expectBoth(fixedWith(pairs: pairsOf(16)), (j) => setPairs(j, 32, pairsOf(16)), ok: true);
      // 17 pasangan butuh 34 anggota unik dari 32 pemain: anggota bukan pemain, tapi batas jumlah sendiri tertolak.
      final many = [...pairsOf(16), const Pair(id: 'q16', player1Id: 'p0', player2Id: 'p1')];
      expectBoth(fixedWith(pairs: many), (j) => setPairs(j, 32, many), ok: false);
    });

    test('fixedPairs: anggota kembar, anggota bukan pemain, id pasangan kembar null', () {
      final dupMember = [
        const Pair(id: 'a', player1Id: 'p0', player2Id: 'p1'),
        const Pair(id: 'b', player1Id: 'p1', player2Id: 'p2'),
      ];
      expectBoth(fixedWith(pairs: dupMember), (j) => setPairs(j, 32, dupMember), ok: false);
      final ghost = [const Pair(id: 'a', player1Id: 'p0', player2Id: 'zzz')];
      expectBoth(fixedWith(pairs: ghost), (j) => setPairs(j, 32, ghost), ok: false);
      final dupId = [
        const Pair(id: 'a', player1Id: 'p0', player2Id: 'p1'),
        const Pair(id: 'a', player1Id: 'p2', player2Id: 'p3'),
      ];
      expectBoth(fixedWith(pairs: dupId), (j) => setPairs(j, 32, dupId), ok: false);
    });

    ActiveTournament withSets(List<SetScore> sets) {
      final a = _build();
      final m = _match(1, 1).copyWith(sets: sets, status: MatchStatus.done);
      return a.copyWith(tournament: a.tournament.copyWith(matches: [m]));
    }

    void setSets(Map<String, dynamic> j, List<SetScore> sets) {
      final m = (j['tournament']['matches'] as List).first as Map<String, dynamic>;
      m['sets'] = [
        for (final s in sets) {'side1': s.side1, 'side2': s.side2},
      ];
      m['status'] = 'done';
    }

    test('sets: 5 set sisi 999 ok; 6 set, sisi 1000, sisi −1 null', () {
      final five = List.filled(5, const SetScore(side1: 999, side2: 0));
      expectBoth(withSets(five), (j) => setSets(j, five), ok: true);
      final six = List.filled(6, const SetScore(side1: 1, side2: 0));
      expectBoth(withSets(six), (j) => setSets(j, six), ok: false);
      const big = [SetScore(side1: 1000, side2: 0)];
      expectBoth(withSets(big), (j) => setSets(j, big), ok: false);
      const neg = [SetScore(side1: -1, side2: 0)];
      expectBoth(withSets(neg), (j) => setSets(j, neg), ok: false);
    });

    test('format: Americano 99 ok, target 100 null', () {
      ActiveTournament withFormat(int target) {
        final a = _build();
        final c = a.config;
        return a.copyWith(
          tournament: a.tournament.copyWith(
            config: TournamentConfig(
              sport: c.sport,
              mode: c.mode,
              matchDurationMinutes: c.matchDurationMinutes,
              courts: c.courts,
              players: c.players,
              format: ScoreFormat(ScoringMethod.americano, target),
            ),
          ),
        );
      }

      void setFormat(Map<String, dynamic> j, int target) {
        _config(j)['scoring'] = 'americano';
        _config(j)['target'] = target;
      }

      expectBoth(withFormat(99), (j) => setFormat(j, 99), ok: true);
      expectBoth(withFormat(100), (j) => setFormat(j, 100), ok: false);
    });

    test('colorIndex 0 dan 9 ok, −1 dan 10 null; courtColors = panjang palet', () {
      expect(TournamentLimits.courtColors, MabarColors.courtPalette.length);
      ActiveTournament withColor(int i) {
        final a = _build();
        return a.copyWith(
          tournament: a.tournament.copyWith(
            config: a.config.copyWith(courts: [a.config.courts.single.copyWith(colorIndex: i)]),
          ),
        );
      }

      for (final (i, ok) in [(0, true), (9, true), (-1, false), (10, false)]) {
        expectBoth(withColor(i), (j) => (_config(j)['courts'] as List).first['colorIndex'] = i, ok: ok);
      }
    });

    test('createdAt: 1969-12-31, 1970-01-01, 9999-12-31 ok; 1968-12-31, 10000-01-01 null', () {
      ActiveTournament at(DateTime d) {
        final a = _build();
        final t = a.tournament;
        return a.copyWith(
          tournament: Tournament(id: t.id, createdAt: d, config: t.config, matches: t.matches),
        );
      }

      for (final (d, ok) in [
        (DateTime.utc(1969, 12, 31), true),
        (DateTime.utc(1970, 1, 1), true),
        (DateTime.utc(9999, 12, 31), true),
        (DateTime.utc(1968, 12, 31), false),
        (DateTime.utc(10000, 1, 1), false),
      ]) {
        expectBoth(at(d), (j) => j['tournament']['createdAt'] = d.toIso8601String(), ok: ok);
      }
    });

    test('matches: R1, R1, R2 ok; R1, R2, R1 null', () {
      ActiveTournament rounds(List<int> r) {
        final a = _build();
        return a.copyWith(
          tournament: a.tournament.copyWith(matches: [for (var i = 0; i < r.length; i++) _match(r[i], i + 1)]),
        );
      }

      void setRounds(Map<String, dynamic> j, List<int> r) {
        final first = (j['tournament']['matches'] as List).first as Map<String, dynamic>;
        j['tournament']['matches'] = [
          for (var i = 0; i < r.length; i++) {...first, 'id': 'x$i', 'roundNumber': r[i], 'matchNumberInRound': i + 1},
        ];
      }

      expectBoth(rounds([1, 1, 2]), (j) => setRounds(j, [1, 1, 2]), ok: true);
      expectBoth(rounds([1, 2, 1]), (j) => setRounds(j, [1, 2, 1]), ok: false);
    });
  });

  group('SEC-3 penjaga (perbaikan review dba)', () {
    ProviderContainer open(ActiveTournament a, {DateTime? now}) {
      final c = ProviderContainer(
        overrides: [
          tournamentProvider.overrideWith(() => LoadedTournament(a)),
          clockProvider.overrideWithValue(() => now ?? _created),
          tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('tempel "Budi " + 200 × a: dipangkas ke 100 unit tanpa spasi akhir', () {
      final names = PlayerNameParser.parse('Budi ${'a' * 200}').names;
      expect(names.single.length, lessThanOrEqualTo(Player.maxNameLength));
      expect(names.single, isNot(endsWith(' ')));
      expect(PlayerNameParser.parse('${'a' * 99} b').names.single, 'a' * 99);
    });

    test('addPlayer nama 150 karakter tersimpan 100', () {
      final c = open(_build(players: 5));
      expect(errorOf(c.read(tournamentProvider.notifier).addPlayer('z' * 150)), isNull);
      expect(c.read(tournamentProvider)!.config.players.last.name, 'z' * 100);
    });

    test('addCourt dan updateCourt: nama court 150 karakter tersimpan 100', () {
      final c = open(_build());
      final ctl = c.read(tournamentProvider.notifier);
      ctl.addCourt(name: 'k' * 150, colorIndex: 1, bookingMinutes: 60);
      expect(c.read(tournamentProvider)!.config.courts.last.name, 'k' * 100);
      ctl.updateCourt(c.read(tournamentProvider)!.config.courts.first.copyWith(name: 'm' * 150));
      expect(c.read(tournamentProvider)!.config.courts.first.name, 'm' * 100);
    });

    test('Tambah round tidak tersedia di 64 pemain total (guard addRounds)', () {
      ActiveTournament fixed(int total) {
        final base = _build(players: total).tournament;
        final done = _match(1, 1).withScore(const [SetScore(side1: 6, side2: 4)]);
        return ActiveTournament(
          tournament: base.copyWith(
            config: TournamentConfig(
              sport: base.config.sport,
              mode: PartnerMode.fixed,
              matchDurationMinutes: 15,
              courts: const [Court(id: 'c1', name: 'Court 1', colorIndex: 0, bookingDurationMinutes: 600)],
              players: base.config.players,
              fixedPairs: const [_pair1, _pair2],
            ),
            matches: [done],
          ),
        );
      }

      expect(fixed(63).canAddRounds, isTrue);
      final c64 = open(fixed(64));
      c64.read(tournamentProvider.notifier).addRounds({'c1': 60});
      expect(c64.read(tournamentProvider)!.matches.length, 1);
      final c63 = open(fixed(63));
      c63.read(tournamentProvider.notifier).addRounds({'c1': 60});
      expect(c63.read(tournamentProvider)!.matches.length, greaterThan(1));
    });

    test('startMinute 52.560.000 + booking 60 dengan jam = createdAt: sisa 60, capacityAhead tidak raksasa', () {
      final a = _build(start: 52560000, booking: 60, duration: 1);
      final court = a.config.courts.single;
      expect(a.remainingBookingMinutes(court, _created), 60);
      expect(a.roundsLeftPerCourt(_created), [60]);
      expect(a.capacityAhead(_created).rounds, 60);
    });

    test('extraRounds Sparing: durasi 1 + booking 525.600 selesai < 1 detik, roundsLeft ≤ 1000', () {
      final base = fixedSparing(const []);
      final a = base.copyWith(
        tournament: base.tournament.copyWith(
          config: TournamentConfig(
            sport: base.config.sport,
            mode: base.config.mode,
            matchDurationMinutes: 1,
            courts: const [
              Court(id: 'c1', name: 'Court 1', colorIndex: 0, bookingDurationMinutes: 525600),
              Court(id: 'c2', name: 'Court 2', colorIndex: 1, bookingDurationMinutes: 525600),
            ],
            players: base.config.players,
            fixedPairs: base.config.fixedPairs,
            format: base.config.format,
            clubs: base.config.clubs,
          ),
        ),
      );
      final club1 = [
        for (final k in ['G1', 'G2', 'G3', 'G4']) clubPairs[k]!,
      ];
      final club2 = [
        for (final k in ['M1', 'M2', 'M3']) clubPairs[k]!,
      ];
      final watch = Stopwatch()..start();
      final plan = SparingFixedGenerator.extraRounds(a, a.tournament.createdAt, club1: club1, club2: club2);
      watch.stop();
      expect(watch.elapsedMilliseconds, lessThan(1000));
      // Rencana dibulatkan ke putaran penuh (bisa sedikit di atas 1000); `addRounds` menolak menulisnya.
      expect(plan.roundsLeft.every((n) => n <= 1000), isTrue);
      expect(plan.schedule.matches.length, lessThan(100000));
    });

    test('decode(encode(x)) == x untuk 128 pemain total', () {
      final a = _build(players: 128, withdrawn: 96);
      final json = TournamentCodec.encode(a);
      expect(TournamentCodec.encode(TournamentCodec.decode(json)!), json);
      final back = TournamentCodec.decode(json)!;
      expect(back.config.players.length, 128);
      expect(back.withdrawnPlayerIds, a.withdrawnPlayerIds);
    });

    test('Tambah round pada round 999 + durasi 1 / booking 525.600: tidak menulis round > 1000, canEncode true', () {
      final players = _players(16);
      final pairs = [for (var i = 0; i < 8; i++) Pair(id: 'q$i', player1Id: 'p${2 * i}', player2Id: 'p${2 * i + 1}')];
      final done = _match(999, 1).withScore(const [SetScore(side1: 6, side2: 4)]);
      final a = ActiveTournament(
        tournament: Tournament(
          id: 't',
          createdAt: _created,
          config: TournamentConfig(
            sport: SportType.padel,
            mode: PartnerMode.fixed,
            matchDurationMinutes: 1,
            courts: const [Court(id: 'c1', name: 'Court 1', colorIndex: 0, bookingDurationMinutes: 525600)],
            players: players,
            fixedPairs: pairs,
          ),
          matches: [done],
        ),
      );
      expect(a.roundsLeftPerCourt(_created), [1]);
      final c = open(a);
      c.read(tournamentProvider.notifier).addRounds({'c1': 60});
      final after = c.read(tournamentProvider)!;
      expect(after.roundCount, 999);
      expect(after.matches.length, 1);
      expect(TournamentCodec.canEncode(after), isTrue);
    });
  });

  group('jepit sumber beku', () {
    test('remainingBookingMinutes ≤ bookingDurationMinutes walau startMinute di depan jam', () {
      final a = _build(booking: 120, start: 600);
      expect(a.remainingBookingMinutes(a.config.courts.single, _created), 120);
      // Jam berjalan sewajarnya: tanpa jepit sama dengan rumus lama.
      expect(a.remainingBookingMinutes(a.config.courts.single, _created.add(const Duration(minutes: 630))), 90);
      expect(a.remainingBookingMinutes(a.config.courts.single, _created.add(const Duration(minutes: 800))), 0);
    });

    test('durasi 1 + booking 525.600: roundsLeftPerCourt ≤ 1000 dan extraRounds < 1 detik, ≤ 1000 round', () {
      final players = _players(16);
      final pairs = [for (var i = 0; i < 8; i++) Pair(id: 'q$i', player1Id: 'p${2 * i}', player2Id: 'p${2 * i + 1}')];
      final active = ActiveTournament(
        tournament: Tournament(
          id: 't',
          createdAt: _created,
          config: TournamentConfig(
            sport: SportType.padel,
            mode: PartnerMode.fixed,
            matchDurationMinutes: 1,
            courts: const [Court(id: 'c1', name: 'Court 1', colorIndex: 0, bookingDurationMinutes: 525600)],
            players: players,
            fixedPairs: pairs,
          ),
          matches: const [],
        ),
      );
      expect(active.roundsLeftPerCourt(_created), [1000]);
      final watch = Stopwatch()..start();
      final plan = RoundRobinGenerator.extraRounds(active, _created);
      watch.stop();
      expect(watch.elapsedMilliseconds, lessThan(1000));
      expect(plan.schedule.matches.map((m) => m.roundNumber).fold(0, (a, b) => a > b ? a : b), lessThanOrEqualTo(1000));
    });
  });

  test('semua batas sekaligus: decode + provider Jadwal/Klasemen/Estimasi < 1 detik', () {
    final all = _players(128);
    final court = [
      for (var i = 0; i < 10; i++)
        Court(id: 'c${i + 1}', name: 'c' * 1000, colorIndex: i, bookingDurationMinutes: 525600, startMinute: 52560000),
    ];
    final active = ActiveTournament(
      tournament: Tournament(
        id: 't',
        createdAt: _created,
        config: TournamentConfig(
          sport: SportType.padel,
          mode: PartnerMode.mixed,
          matchDurationMinutes: 1,
          courts: court,
          players: [for (final p in all) Player(id: p.id, name: 'n' * 1000)],
          name: 'x' * 1000,
        ),
        matches: [
          for (var r = 1; r <= 1000; r++)
            for (var k = 1; k <= 16; k++) _match(r, k, court: 'c${(k % 10) + 1}'),
        ],
      ),
      withdrawnPlayerIds: {for (var i = 32; i < 128; i++) 'p$i'},
    );
    final watch = Stopwatch()..start();
    expect(TournamentCodec.canEncode(active), isTrue);
    final back = TournamentCodec.decode(TournamentCodec.encode(active));
    expect(back, isNotNull);
    final container = ProviderContainer(
      overrides: [
        tournamentProvider.overrideWith(() => LoadedTournament(back!)),
        clockProvider.overrideWithValue(() => _created),
      ],
    );
    addTearDown(container.dispose);
    final read = container.read(tournamentProvider)!;
    container.read(standingEntriesProvider);
    read.capacityAhead(_created, {for (final c in read.config.courts) c.id: 600});
    read.courtsAvailableAt(_created);
    read.canGenerateNextRound(_created);
    watch.stop();
    // ignore: avoid_print
    print('semua batas sekaligus: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });
}
