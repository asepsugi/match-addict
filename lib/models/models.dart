import 'dart:math';

import 'package:flutter/foundation.dart';

/// Jenis permainan.
enum SportType { tennis, padel }

extension SportTypeX on SportType {
  String get label => switch (this) {
    SportType.tennis => 'Tennis',
    SportType.padel => 'Padel',
  };

  /// Default durasi per match (menit).
  int get defaultMatchDurationMinutes => switch (this) {
    SportType.tennis => 20,
    SportType.padel => 15,
  };

  String get assetPath => switch (this) {
    SportType.tennis => 'assets/images/racket_tennis.png',
    SportType.padel => 'assets/images/racket_padel.png',
  };
}

// Nilai baru selalu di akhir: codec menyimpan `name`, dan versi lama menolak nama yang tidak dikenalnya (logic.md §14.6).
enum PartnerMode { fixed, mixed, mexicano }

extension PartnerModeX on PartnerMode {
  String get label => switch (this) {
    PartnerMode.fixed => 'Fixed',
    PartnerMode.mixed => 'Mixed',
    PartnerMode.mexicano => 'Mexicano',
  };

  /// Round dibuat satu per satu (Mixed dan Mexicano), bukan jadwal penuh di awal seperti Fixed (logic.md §14.1).
  bool get isEndless => this != PartnerMode.fixed;
}

/// Format skor satu match, dipilih host di Konfigurasi (`design/spec/logic.md` §1).
enum ScoringMethod {
  /// Siapa duluan menang N game, match langsung selesai. Sah: N lawan 0..N−1. Tidak pernah seri.
  raceTo,

  /// Paling banyak N game; boleh berhenti begitu satu tim pasti menang ([ScoreFormat.minWinningScore]). Seri kalau
  /// N genap dan skornya sama dengan total penuh.
  bestOf,

  /// Poin reli, paling banyak N poin per match, boleh berhenti lebih awal seperti Best of; seri kalau N genap.
  americano,
}

extension ScoringMethodX on ScoringMethod {
  /// Urutan segmented control di Konfigurasi.
  static const selectable = ScoringMethod.values;

  String get label => switch (this) {
    ScoringMethod.raceTo => 'Race to',
    ScoringMethod.bestOf => 'Best of',
    ScoringMethod.americano => 'Americano',
  };

  /// Satuan skor: "game" atau "poin".
  String get unit => this == ScoringMethod.americano ? 'poin' : 'game';

  /// Batas N yang boleh dipilih. Americano dibatasi kotak skor 2 digit.
  int get minTarget => switch (this) {
    ScoringMethod.raceTo => 2,
    ScoringMethod.bestOf => 1,
    ScoringMethod.americano => 2,
  };

  int get maxTarget => switch (this) {
    ScoringMethod.raceTo => 9,
    ScoringMethod.bestOf => 15,
    ScoringMethod.americano => 99,
  };

  int get defaultTarget => switch (this) {
    ScoringMethod.raceTo => 6,
    ScoringMethod.bestOf => 5,
    ScoringMethod.americano => 21,
  };

  /// N yang diketik dikembalikan ke batas terdekat (stepper memang tidak bisa keluar batas).
  int clampTarget(int target) => target.clamp(minTarget, maxTarget);
}

/// Format skor turnamen: metode + N. Semua format disimpan sebagai satu [SetScore] per match, jadi ranking, share, dan codec tidak perlu bercabang per format.
@immutable
class ScoreFormat {
  final ScoringMethod method;

  /// N: target game (Race to), jumlah game (Best of), atau total poin (Americano).
  final int target;

  const ScoreFormat(this.method, this.target);

  /// Default kedua olahraga.
  static const standard = ScoreFormat(ScoringMethod.raceTo, 6);

  /// "Race to 6", "Best of 5", "Americano 21".
  String get label => '${method.label} $target';

  String get unit => method.unit;

  bool get isValid => target >= method.minTarget && target <= method.maxTarget;

  /// Bisa berakhir seri — menentukan ada tidaknya kolom D (W–L–D) di Peringkat.
  bool get canDraw => switch (method) {
    ScoringMethod.raceTo => false,
    ScoringMethod.bestOf || ScoringMethod.americano => target.isEven,
  };

  /// Best of & Americano: total paling banyak N, jadi kotak lawan yang masih kosong terisi otomatis `N − x`.
  bool get fillsOpponent => method == ScoringMethod.bestOf || method == ScoringMethod.americano;

  /// Isi satu kotak skor paling tinggi N: Race to N berhenti begitu satu tim mencapai N, Best of / Americano
  /// tidak bisa melebihi total.
  int get maxPerSide => target;

  /// Skor menang terkecil Best of / Americano: ⌊N ÷ 2⌋ + 1 (Americano 21 → 11, 24 → 13; Best of 5 → 3). Begitu
  /// tercapai lawan tidak mungkin mengejar, jadi match boleh berhenti sebelum total N.
  int get minWinningScore => target ~/ 2 + 1;

  /// Game/poin untuk pemenang WO (PRD 4.4): Race to N → N; Best of & Americano → rata-rata skor dari
  /// match yang dia mainkan sendiri ([ownAverage], null kalau belum pernah main), dibulatkan (,5 ke atas),
  /// tapi tidak pernah di bawah [minWinningScore] — supaya menang WO tidak bernilai skor kalah.
  int woWinnerScore(double? ownAverage) => switch (method) {
    ScoringMethod.raceTo => target,
    ScoringMethod.bestOf || ScoringMethod.americano =>
      ownAverage == null ? minWinningScore : max(ownAverage.round(), minWinningScore),
  };

  ScoreFormat withTarget(int target) => ScoreFormat(method, method.clampTarget(target));

  /// Format saat kartu Mexicano dipilih (keputusan 34, AC-M1): Mexicano hanya Americano, jadi Americano N tetap dan
  /// Race to / Best of menjadi Americano 21.
  ScoreFormat get forMexicano =>
      method == ScoringMethod.americano ? this : const ScoreFormat(ScoringMethod.americano, 21);

  /// Format babak gugur (GU9): match gugur harus punya pemenang, jadi Best of / Americano N genap naik ke N + 1
  /// (Best of 6 → 7, Americano 98 → 99); Race to tidak pernah seri, tetap.
  ScoreFormat get forKnockout =>
      method == ScoringMethod.raceTo || target.isOdd ? this : ScoreFormat(method, target + 1);

  /// Sah untuk babak gugur: sah biasa dan tidak bisa seri.
  bool get isValidKnockout => isValid && (method == ScoringMethod.raceTo || target.isOdd);

  @override
  bool operator ==(Object other) => other is ScoreFormat && other.method == method && other.target == target;

  @override
  int get hashCode => Object.hash(method, target);

  @override
  String toString() => label;
}

enum RankingMethod { winPercent, totalGames, pointPercent }

extension RankingMethodX on RankingMethod {
  String get label => switch (this) {
    RankingMethod.winPercent => 'Win %',
    RankingMethod.totalGames => 'Total Point',
    RankingMethod.pointPercent => 'Point %',
  };
}

enum MatchStatus {
  pending, // belum dimain
  done, // skor sudah terinput
  wo, // walkover — salah satu pair menang otomatis
  cancelled, // tidak dimainkan (turnamen dihentikan sebelum match)
}

enum WoReason { absent, injury, timeOut, other }

extension WoReasonX on WoReason {
  String get label => switch (this) {
    WoReason.absent => 'Absen',
    WoReason.injury => 'Cedera',
    WoReason.timeOut => 'Waktu habis',
    WoReason.other => 'Lainnya',
  };
}

/// Babak gugur Grup + Gugur (logic.md §18.1); urutan = urutan main.
enum KnockoutRound { quarterfinal, semifinal, thirdPlace, finalRound }

extension KnockoutRoundX on KnockoutRound {
  String get label => switch (this) {
    KnockoutRound.quarterfinal => 'Perempat final',
    KnockoutRound.semifinal => 'Semifinal',
    KnockoutRound.thirdPlace => 'Perebutan juara 3',
    KnockoutRound.finalRound => 'Final',
  };

  /// Label pendek (GU1): hanya Perebutan juara 3 yang dipendekkan.
  String get shortLabel => this == KnockoutRound.thirdPlace ? 'Juara 3' : label;

  /// Kode baris match di UI ("QF1", "SF2"); Final dan Juara 3 hanya satu match, jadi tanpa kode (21a). Bukan kode
  /// simpanan: itu [KnockoutPhase.code] ("PF1", logic.md §21.1).
  String? get codePrefix => switch (this) {
    KnockoutRound.quarterfinal => 'QF',
    KnockoutRound.semifinal => 'SF',
    KnockoutRound.thirdPlace || KnockoutRound.finalRound => null,
  };

  /// Teks tab round (keputusan 152): "QF", "SF", "Juara 3", "Final".
  String get tabLabel => switch (this) {
    KnockoutRound.quarterfinal => 'QF',
    KnockoutRound.semifinal => 'SF',
    KnockoutRound.thirdPlace => 'Juara 3',
    KnockoutRound.finalRound => 'Final',
  };
}

/// Hasil Buat bagan (logic.md §21.1, 21.5) yang dikonsumsi `KnockoutBracket.build`. Di model, bukan di services, supaya
/// bagan dan peringkat tidak saling meng-import.
@immutable
class Seeding {
  /// Per grup `[slot1, slot2]` id pasangan, indeks 0 = Grup A.
  final List<List<String>> groupSlots;

  /// 3 grup: indeks grup J1, J2, J3. Kosong di 2/4 grup.
  final List<int> champions;

  /// 3 grup: `[WC1, WC2]` id pasangan, sebelum tukar. Kosong di 2/4 grup.
  final List<String> wildcards;

  const Seeding({required this.groupSlots, this.champions = const [], this.wildcards = const []});
}

/// Grup + Gugur (PRD §16): pembagian grup dan format tiap babak gugur. Format fase grup = `config.format`.
@immutable
class GroupKnockout {
  /// 2, 3, atau 4.
  final int groupCount;

  /// Id pasangan per grup, indeks 0..3 = Grup A..D. Urutan di dalam grup = urutan round-robin (urutan masuk di layar
  /// Grup, 19s), bukan urutan `fixedPairs`. Kosong sampai layar Grup selesai.
  final List<List<String>> groups;

  /// Satu format per babak yang dimainkan. Juara 3 tetap ada walau [thirdPlace] false, supaya "Ada" lagi memulihkan
  /// formatnya (19g).
  final Map<KnockoutRound, ScoreFormat> formats;

  final bool thirdPlace;

  /// `[WC1, WC2]` id pasangan: hanya 3 grup **setelah** Buat bagan; kosong di 2/4 grup dan sebelum bagan (§21.1).
  final List<String> wildcards;

  const GroupKnockout({
    required this.groupCount,
    this.groups = const [],
    required this.formats,
    required this.thirdPlace,
    this.wildcards = const [],
  });

  /// Konfigurasi/layar Grup/Buat bagan/ubah format mengganti isi; [groupCount] ikut apa adanya. Semua bidang lain wajib
  /// terbawa (jebakan §21.12 #1: lupa satu = wildcard/format hilang diam-diam).
  GroupKnockout copyWith({
    List<List<String>>? groups,
    Map<KnockoutRound, ScoreFormat>? formats,
    bool? thirdPlace,
    List<String>? wildcards,
  }) => GroupKnockout(
    groupCount: groupCount,
    groups: groups ?? this.groups,
    formats: formats ?? this.formats,
    thirdPlace: thirdPlace ?? this.thirdPlace,
    wildcards: wildcards ?? this.wildcards,
  );

  /// 'A'..'D'.
  static String letter(int group) => String.fromCharCode(0x41 + group);

  /// Indeks grup pasangan ini, null kalau tidak di grup mana pun.
  int? groupOfPair(String pairId) {
    for (final (g, ids) in groups.indexed) {
      if (ids.contains(pairId)) return g;
    }
    return null;
  }

  /// Babak yang dimainkan, urut main = urutan baris sheet Gugur (19e).
  List<KnockoutRound> get rounds => [
    if (groupCount >= 3) KnockoutRound.quarterfinal,
    KnockoutRound.semifinal,
    if (thirdPlace) KnockoutRound.thirdPlace,
    KnockoutRound.finalRound,
  ];
}

/// Fase sebuah match Grup + Gugur; null di semua turnamen lain.
sealed class MatchPhase {
  const MatchPhase();

  /// Kode simpanan: 'A'..'D' / 'PF1' / 'SF2' / 'F' / 'J3'. Teks UI dari label babak, bukan dari sini.
  String get code;
}

final class GroupPhase extends MatchPhase {
  /// Indeks grup, 0 = Grup A.
  final int group;
  const GroupPhase(this.group);

  @override
  String get code => GroupKnockout.letter(group);

  @override
  bool operator ==(Object other) => other is GroupPhase && other.group == group;

  @override
  int get hashCode => group.hashCode;
}

final class KnockoutPhase extends MatchPhase {
  final KnockoutRound round;

  /// 1-basis: QF1..QF4, SF1..SF2; Final dan Juara 3 = 1.
  final int slot;
  const KnockoutPhase(this.round, this.slot);

  /// Tetap "PF" walau UI menulis "QF" (keputusan 152): app 3.9.x dan decoder membaca simpanan 2/4 grup tanpa kode kedua.
  @override
  String get code => switch (round) {
    KnockoutRound.quarterfinal => 'PF$slot',
    KnockoutRound.semifinal => 'SF$slot',
    KnockoutRound.thirdPlace => 'J3',
    KnockoutRound.finalRound => 'F',
  };

  @override
  bool operator ==(Object other) => other is KnockoutPhase && other.round == round && other.slot == slot;

  @override
  int get hashCode => Object.hash(round, slot);
}

@immutable
class Player {
  final String id;
  final String name;

  /// Sparing: id [Club] pemain ini, wajib untuk setiap pemain turnamen sparing (asli, pengganti, baru, yang keluar);
  /// null di turnamen biasa. Pemain tidak pernah pindah klub (K8), jadi [copyWith] selalu membawanya.
  final String? clubId;

  /// Batas nama yang ditulis penulis baru (parser tempel, Tambah/Ubah pemain); `TournamentLimits.clip`.
  static const maxNameLength = 100;

  const Player({required this.id, required this.name, this.clubId});

  Player copyWith({String? name}) => Player(id: id, name: name ?? this.name, clubId: clubId);
}

/// Sparing: satu dari dua klub (PRD §13). Tidak berubah selama turnamen.
@immutable
class Club {
  final String id;
  final String name;
  const Club({required this.id, required this.name});
}

@immutable
class Court {
  final String id;
  final String name; // "Court 1" atau "Merah" dst
  final int colorIndex; // 0-9 index ke MabarColors.courtPalette
  final int bookingDurationMinutes;

  /// Menit sejak turnamen dimulai saat booking court ini mulai: 0 untuk court dari Konfigurasi, menit berjalan untuk
  /// court yang ditambah di tengah turnamen atau dipesan ulang setelah habis (Kelola court, logic.md §10).
  final int startMinute;

  /// Batas nama court yang ditulis penulis baru (Konfigurasi, Kelola court); `TournamentLimits.clip`.
  static const maxNameLength = 100;

  const Court({
    required this.id,
    required this.name,
    required this.colorIndex,
    required this.bookingDurationMinutes,
    this.startMinute = 0,
  });

  /// Ujung booking, dalam menit sejak turnamen dimulai.
  int get endMinute => startMinute + bookingDurationMinutes;

  Court copyWith({String? name, int? colorIndex, int? bookingDurationMinutes, int? startMinute}) => Court(
    id: id,
    name: name ?? this.name,
    colorIndex: colorIndex ?? this.colorIndex,
    bookingDurationMinutes: bookingDurationMinutes ?? this.bookingDurationMinutes,
    startMinute: startMinute ?? this.startMinute,
  );
}

@immutable
class Pair {
  final String id;
  final String player1Id;
  final String player2Id;
  const Pair({required this.id, required this.player1Id, required this.player2Id});

  /// Sisi match gugur yang belum diketahui ("Pemenang SF1"). Hanya di match `KnockoutPhase` pending/cancelled (I7);
  /// teksnya dari bagan, bukan dari nama pemain.
  static const tbd = Pair(id: '', player1Id: '', player2Id: '');

  bool get isTbd => id.isEmpty;

  bool contains(String playerId) => player1Id == playerId || player2Id == playerId;
  List<String> get playerIds => [player1Id, player2Id];
}

@immutable
class SetScore {
  final int side1;
  final int side2;
  const SetScore({required this.side1, required this.side2});
}

/// Satu match antara 2 pair. Pair bisa fixed (dari tournament.pairs) atau ad-hoc (mixed).
@immutable
class MatchGame {
  final String id;
  final int roundNumber;
  final int matchNumberInRound;
  final String courtId;
  final Pair pair1;
  final Pair pair2;
  final List<SetScore> sets;
  final MatchStatus status;
  final String? woLoserPairId; // pair yang WO (kalah); pemenang = pair sebelahnya
  final WoReason? woReason;

  /// Grup + Gugur saja; null di semua turnamen lain. Wajib dibawa [copyWith] dan [_with], kalau tidak menyimpan skor
  /// mengubah match gugur jadi match biasa (logic.md §18.12 #1).
  final MatchPhase? phase;

  const MatchGame({
    required this.id,
    required this.roundNumber,
    required this.matchNumberInRound,
    required this.courtId,
    required this.pair1,
    required this.pair2,
    this.sets = const [],
    this.status = MatchStatus.pending,
    this.woLoserPairId,
    this.woReason,
    this.phase,
  });

  /// [pair1]/[pair2]: sisi gugur yang diisi pemenang maju (`KnockoutBracket.resolve`).
  MatchGame copyWith({
    List<SetScore>? sets,
    MatchStatus? status,
    String? woLoserPairId,
    WoReason? woReason,
    Pair? pair1,
    Pair? pair2,
  }) => MatchGame(
    id: id,
    roundNumber: roundNumber,
    matchNumberInRound: matchNumberInRound,
    courtId: courtId,
    pair1: pair1 ?? this.pair1,
    pair2: pair2 ?? this.pair2,
    sets: sets ?? this.sets,
    status: status ?? this.status,
    woLoserPairId: woLoserPairId ?? this.woLoserPairId,
    woReason: woReason ?? this.woReason,
    phase: phase,
  );

  /// Bisa dibuka ke Input Skor dari sisi match sendiri: bukan "Tidak dimainkan" (cancelled) dan kedua sisi sudah
  /// diketahui (gugur: sisi "tbd" menunggu hasil match sebelumnya).
  bool get isScorable => status != MatchStatus.cancelled && !pair1.isTbd && !pair2.isTbd;

  /// Skor disimpan: status selesai, sisa WO lama (pasangan & alasan) dibuang — membuka match WO di Input
  /// Skor lalu menyimpan skor mengubahnya jadi match biasa.
  MatchGame withScore(List<SetScore> sets) => _with(sets: sets, status: MatchStatus.done);

  /// WO dengan alasan persis [reason]: null benar-benar menghapus alasan lama (tidak seperti [copyWith]).
  /// Skor lama tetap disimpan supaya kembali terisi kalau WO-nya dibatalkan lewat Input Skor.
  MatchGame asWalkover({required String loserPairId, WoReason? reason}) =>
      _with(sets: sets, status: MatchStatus.wo, woLoserPairId: loserPairId, woReason: reason);

  /// Kosongkan skor (PRD §17, logic.md §19.1): skor dan sisa WO dibuang, match kembali Belum — atau Tidak dimainkan
  /// kalau turnamen sudah diakhiri ([finished]), supaya turnamen yang diakhiri tidak pernah punya match Belum (R4).
  /// Lewat [_with] karena [copyWith] tidak bisa mengembalikan WO ke null dan `phase` wajib ikut.
  MatchGame cleared({required bool finished}) =>
      _with(sets: const [], status: finished ? MatchStatus.cancelled : MatchStatus.pending);

  /// Hapus WO: kembali ke skor lama yang disimpan [asWalkover] kalau ada (Selesai), kalau tidak sama dengan [cleared].
  MatchGame withoutWalkover({required bool finished}) =>
      sets.isEmpty ? cleared(finished: finished) : _with(sets: sets, status: MatchStatus.done);

  MatchGame _with({required List<SetScore> sets, required MatchStatus status, String? woLoserPairId, WoReason? woReason}) =>
      MatchGame(
        id: id,
        roundNumber: roundNumber,
        matchNumberInRound: matchNumberInRound,
        courtId: courtId,
        pair1: pair1,
        pair2: pair2,
        sets: sets,
        status: status,
        woLoserPairId: woLoserPairId,
        woReason: woReason,
        phase: phase,
      );

  int get pair1TotalGames => sets.fold(0, (sum, s) => sum + s.side1);
  int get pair2TotalGames => sets.fold(0, (sum, s) => sum + s.side2);

  /// Winner pair id (null kalau pending/cancelled).
  String? get winnerPairId {
    switch (status) {
      case MatchStatus.pending:
      case MatchStatus.cancelled:
        return null;
      case MatchStatus.wo:
        return woLoserPairId == pair1.id ? pair2.id : pair1.id;
      case MatchStatus.done:
        int p1Sets = 0, p2Sets = 0;
        for (final s in sets) {
          if (s.side1 > s.side2)
            p1Sets++;
          else if (s.side2 > s.side1)
            p2Sets++;
        }
        if (p1Sets == p2Sets) return null; // draw
        return p1Sets > p2Sets ? pair1.id : pair2.id;
    }
  }
}

/// Konfigurasi turnamen (immutable snapshot dari setup).
@immutable
class TournamentConfig {
  final SportType sport;
  final PartnerMode mode;
  final int matchDurationMinutes;
  final List<Court> courts;
  final List<Player> players;
  final List<Pair>? fixedPairs; // null kalau mode = mixed
  final ScoreFormat format;

  /// Nama bebas dari Atur turnamen (mis. "PB Garuda x Matcha Club"); null = tanpa nama, semua tampilan
  /// memakai olahraga · mode seperti biasa. Hanya diisi di awal, tidak bisa diubah.
  final String? name;

  /// Sparing: tepat dua klub, urutan = klub pertama (blok atas layar Pemain, selalu `pair1`), klub kedua. Null =
  /// turnamen biasa; setiap cabang sparing dimulai dari [isSparing].
  final List<Club>? clubs;

  /// Grup + Gugur (Fixed turnamen biasa saja). Null = round-robin dan semua mode lain; setiap cabang Grup + Gugur
  /// dimulai dari [isGroupKnockout].
  final GroupKnockout? groupKnockout;

  const TournamentConfig({
    required this.sport,
    required this.mode,
    required this.matchDurationMinutes,
    required this.courts,
    required this.players,
    this.fixedPairs,
    this.format = ScoreFormat.standard,
    this.name,
    this.clubs,
    this.groupKnockout,
  });

  bool get isSparing => clubs != null;

  bool get isGroupKnockout => groupKnockout != null;

  /// Satu-satunya jalan ke format sebuah match (Input Skor, keypad, WO, label baris, caption): match gugur memakai
  /// format babaknya, selain itu [format]. Rilis tetap total (babak tanpa format → [format]) seperti helper klub di
  /// bawah; `assert` menangkap config gugur yang lupa format babaknya saat debug/test.
  ScoreFormat formatFor(MatchGame m) {
    final phase = m.phase;
    if (phase is! KnockoutPhase) return format;
    assert(groupKnockout?.formats[phase.round] != null, 'format babak ${phase.round} tidak ada');
    return groupKnockout?.formats[phase.round] ?? format;
  }

  /// Batas nama turnamen: muat dua baris di poster Story.
  static const maxNameLength = 40;

  /// Batas court di Konfigurasi dan Kelola court.
  static const maxCourts = 10;

  /// Batas `roundNumber` yang dibaca/ditulis (docs/security.md #4); dipakai codec, `TournamentLimits`, dan jepit
  /// [ActiveTournament.roundsLeftPerCourt].
  static const maxRoundNumber = 1000;

  /// Batas pemain (aktif, untuk Mixed) di layar Pemain dan Kelola pemain, sama untuk Fixed dan Mixed.
  static const minPlayers = 4;
  static const maxPlayers = 32;

  /// Langkah stepper durasi; durasi selalu kelipatannya.
  static const durationStep = 5;

  /// Durasi yang diketik host dibulatkan ke kelipatan 5 terdekat, minimal 5 (22 → 20, 23 → 25, 2 → 5).
  static int roundDuration(int minutes) =>
      max(durationStep, ((minutes + durationStep ~/ 2) ~/ durationStep) * durationStep);

  /// Max round berdasarkan durasi booking terpendek dari semua court.
  int get maxRounds {
    if (courts.isEmpty || matchDurationMinutes <= 0) return 0;
    final minBooking = courts.map((c) => c.bookingDurationMinutes).reduce((a, b) => a < b ? a : b);
    return minBooking ~/ matchDurationMinutes;
  }

  int get courtCount => courts.length;

  // Helper klub di bawah sengaja total (id tak dikenal → null / daftar kosong, tidak melempar): decoder hanya menjamin
  // bentuk simpanan, bukan keadaan (docs/data.md → Sparing), dan di turnamen biasa semuanya null / kosong.

  Player? playerById(String id) => players.where((p) => p.id == id).firstOrNull;

  Club? clubById(String? id) => id == null ? null : clubs?.where((c) => c.id == id).firstOrNull;

  Club? clubOfPlayer(String playerId) => clubById(playerById(playerId)?.clubId);

  /// Klub pasangan = klub kedua anggotanya (S2); null kalau salah satu anggota tidak dikenal atau klubnya berbeda.
  Club? clubOfPair(Pair pair) {
    final club = clubOfPlayer(pair.player1Id);
    return club != null && club.id == clubOfPlayer(pair.player2Id)?.id ? club : null;
  }

  /// Semua pemain klub ini, termasuk yang sudah keluar, urut `players`.
  List<Player> playersOfClub(String clubId) => [
    for (final p in players)
      if (p.clubId == clubId) p,
  ];

  /// Pasangan Fixed klub ini; urutan daftar = indeks generator (G1…, M1…), jadi tidak diurutkan ulang.
  List<Pair> pairsOfClub(String clubId) => [
    for (final pair in fixedPairs ?? const <Pair>[])
      if (clubOfPair(pair)?.id == clubId) pair,
  ];

  // `clubs` ikut tanpa parameter: klub tidak berubah selama turnamen (Pitfall copyWith di CLAUDE.md). `groupKnockout`
  // wajib ikut juga, kalau tidak Kelola court dsb. diam-diam mengubah turnamen jadi round-robin. Akibatnya copyWith
  // tidak bisa mengosongkan `groupKnockout` (null = tetap); turnamen round-robin dibuat dengan konstruktor.
  TournamentConfig copyWith({
    List<Player>? players,
    List<Court>? courts,
    List<Pair>? fixedPairs,
    GroupKnockout? groupKnockout,
  }) => TournamentConfig(
    sport: sport,
    mode: mode,
    matchDurationMinutes: matchDurationMinutes,
    courts: courts ?? this.courts,
    players: players ?? this.players,
    fixedPairs: fixedPairs ?? this.fixedPairs,
    format: format,
    name: name,
    clubs: clubs,
    groupKnockout: groupKnockout ?? this.groupKnockout,
  );
}

@immutable
class Tournament {
  final String id;
  final DateTime createdAt;
  final TournamentConfig config;
  final List<MatchGame> matches;
  final bool isFinished; // ditandai true saat host tekan "Selesaikan Turnamen" atau semua match done
  const Tournament({
    required this.id,
    required this.createdAt,
    required this.config,
    this.matches = const [],
    this.isFinished = false,
  });

  Tournament copyWith({TournamentConfig? config, List<MatchGame>? matches, bool? isFinished}) => Tournament(
    id: id,
    createdAt: createdAt,
    config: config ?? this.config,
    matches: matches ?? this.matches,
    isFinished: isFinished ?? this.isFinished,
  );
}

/// Turnamen yang sedang berjalan + metadata jadwal yang tidak disimpan di
/// [Tournament] (pair yang bye per round).
@immutable
class ActiveTournament {
  final Tournament tournament;
  final Map<int, String> byePairIdByRound;

  /// Pemain yang istirahat, per nomor round (mode Mixed).
  final Map<int, List<String>> restingPlayerIdsByRound;

  /// Mode Mixed: pemain yang keluar di tengah turnamen. Sengaja tidak dihapus
  /// dari `config.players` supaya nama di match lama dan peringkatnya tetap ada.
  final Set<String> withdrawnPlayerIds;

  /// Fixed: putaran tambahan yang sudah dibuat setelah round-robin (`RoundRobinGenerator.extend`), supaya tambahan
  /// berikutnya melanjutkan urutan lawan — juga setelah pasangan diatur ulang, saat jumlah match per putaran berubah.
  final int extraPutaran;

  /// Fixed sparing: semua pasangan yang tidak main per round (klub pertama dulu, urut daftar pasangan) — bisa lebih
  /// dari satu, jadi tidak muat di [byePairIdByRound] yang tetap milik Fixed biasa (kosong di sparing).
  final Map<int, List<String>> restingPairIdsByRound;

  const ActiveTournament({
    required this.tournament,
    this.byePairIdByRound = const {},
    this.restingPlayerIdsByRound = const {},
    this.withdrawnPlayerIds = const {},
    this.extraPutaran = 0,
    this.restingPairIdsByRound = const {},
  });

  TournamentConfig get config => tournament.config;
  List<MatchGame> get matches => tournament.matches;

  /// Pemain yang ikut dijadwalkan di round berikutnya.
  List<Player> get activePlayers => [
    for (final p in config.players)
      if (!withdrawnPlayerIds.contains(p.id)) p,
  ];

  /// Sparing: pemain aktif klub ini (kosong untuk klub tak dikenal / turnamen biasa).
  List<Player> activePlayersOfClub(String clubId) => [
    for (final p in activePlayers)
      if (p.clubId == clubId) p,
  ];

  /// Mixed sparing: pemain aktif klub pertama dan klub kedua, urut daftar pemain. Kosong di turnamen biasa.
  (List<Player>, List<Player>) get activePlayersByClub {
    final clubs = config.clubs;
    if (clubs == null) return (const [], const []);
    return (activePlayersOfClub(clubs[0].id), activePlayersOfClub(clubs[1].id));
  }

  /// Sparing (logic.md §13.6): court aktif `C' = min(court, ⌊n1 ÷ 2⌋, ⌊n2 ÷ 2⌋)`, karena tiap match butuh dua pemain
  /// dari tiap klub. [courts] null = batas dari pemain saja (`capacityAhead.matchesPerRound`). Satu-satunya rumus C'
  /// Mixed sparing — generator, daftar istirahat, Kelola court, Lanjutkan, estimasi — supaya semuanya tidak pernah
  /// berbeda; letaknya di model karena [capacityAhead] juga memakainya. Turnamen biasa tetap `slotsFor`.
  static int sparingActiveCourts({int? courts, required int club1, required int club2}) {
    final byPlayers = min(club1 ~/ 2, club2 ~/ 2);
    return courts == null ? byPlayers : min(courts, byPlayers);
  }

  /// Mixed sparing: klub yang membatasi match per round dari sisi pemain — ⌊aktif ÷ 2⌋ terkecil, sama → yang pemainnya
  /// lebih sedikit, masih sama → klub pertama — untuk kalimat Lanjutkan "maks n match per round ({klub} n pemain)"
  /// (15j). Null di turnamen biasa.
  Club? get sparingLimitingClub {
    final clubs = config.clubs;
    if (clubs == null) return null;
    final (club1, club2) = activePlayersByClub;
    final byPairs = (club2.length ~/ 2).compareTo(club1.length ~/ 2);
    final second = byPairs < 0 || (byPairs == 0 && club2.length < club1.length);
    return second ? clubs[1] : clubs[0];
  }

  /// Fixed sparing: pasangan yang istirahat di [round] per klub, urut `config.clubs` (klub pertama dulu) lalu urutan
  /// tercatat. Pasangan lama yang sudah diatur ulang tetap ketemu lewat [pairById]; id yang tidak dikenal dilewati,
  /// supaya layar tidak gagal karena simpanan yang janggal. Kosong di turnamen biasa.
  List<({Club club, List<Pair> pairs})> restingPairsByClub(int round) {
    final clubs = config.clubs;
    if (clubs == null) return const [];
    final pairs = [
      for (final id in restingPairIdsByRound[round] ?? const <String>[])
        if (pairById(id) case final pair?) pair,
    ];
    return [
      for (final club in clubs)
        (
          club: club,
          pairs: [
            for (final p in pairs)
              if (config.clubOfPair(p)?.id == club.id) p,
          ],
        ),
    ];
  }

  /// Mixed sparing: pemain yang istirahat di [round] (round lewat, catatan saat round itu dibuat) per klub, urut
  /// `config.clubs` lalu urut daftar pemain — sama dengan kolom Prioritas round terakhir. Id yang tidak dikenal
  /// dilewati. Kosong di turnamen biasa.
  List<({Club club, List<Player> players})> restingPlayersByClub(int round) {
    final clubs = config.clubs;
    if (clubs == null) return const [];
    final ids = {...?restingPlayerIdsByRound[round]};
    return [
      for (final club in clubs)
        (
          club: club,
          players: [
            for (final p in config.players)
              if (ids.contains(p.id) && p.clubId == club.id) p,
          ],
        ),
    ];
  }

  /// Kelola pemain: Keluarkan mati kalau total aktif tinggal [TournamentConfig.minPlayers], dan di sparing juga kalau
  /// klub pemain itu tinggal 2 aktif — kurang dari itu klubnya tidak bisa mengisi satu sisi match (AC-S12).
  bool canWithdraw(String playerId) {
    if (activePlayers.length <= TournamentConfig.minPlayers) return false;
    if (!config.isSparing) return true;
    final clubId = config.playerById(playerId)?.clubId;
    return clubId != null && activePlayersOfClub(clubId).length > 2;
  }

  /// Kelola pemain: Kembalikan untuk pemain yang keluar. Mexicano hanya kalau dia hadir (main atau tercatat istirahat)
  /// di setiap round yang sudah dibuat — tidak ada pemain telat di Mexicano (keputusan 39, U5). Dihitung dari kehadiran,
  /// bukan dari kapan dikeluarkan, jadi Batalkan round yang dibuat tanpa dia menghidupkan Kembalikan lagi (16g).
  bool canReinstate(String playerId) {
    if (!withdrawnPlayerIds.contains(playerId)) return false;
    if (config.mode != PartnerMode.mexicano) return true;
    for (var r = 1; r <= roundCount; r++) {
      final present =
          (restingPlayerIdsByRound[r]?.contains(playerId) ?? false) ||
          matchesOfRound(r).any((m) => m.pair1.contains(playerId) || m.pair2.contains(playerId));
      if (!present) return false;
    }
    return true;
  }

  /// Sparing: klub pasangan ber-id [pairId], juga pasangan lama yang sudah diatur ulang ([pairById]).
  Club? clubOfPairId(String pairId) {
    final pair = pairById(pairId);
    return pair == null ? null : config.clubOfPair(pair);
  }

  int get roundCount => matches.isEmpty ? 0 : matches.last.roundNumber;

  List<MatchGame> matchesOfRound(int round) => matches.where((m) => m.roundNumber == round).toList();

  /// Mixed: pemain aktif yang absen di salah satu round yang sudah dibuat — tidak main dan tidak tercatat istirahat,
  /// artinya masuk telat atau kembali setelah keluar. Mereka yang menyusul dengan jeda di
  /// `EndlessRoundGenerator.priorityOrder`.
  Set<String> get latePlayerIds {
    final late = <String>{};
    for (var r = 1; r <= roundCount; r++) {
      final present = {
        ...?restingPlayerIdsByRound[r],
        for (final m in matchesOfRound(r)) ...[...m.pair1.playerIds, ...m.pair2.playerIds],
      };
      late.addAll(activePlayers.map((p) => p.id).where((id) => !present.contains(id)));
    }
    return late;
  }

  /// Match [m] boleh dibuka ke Input Skor: [MatchGame.isScorable] dan round-nya tidak terkunci (round depan
  /// terkunci selama turnamen belum diakhiri; setelah diakhiri semua round terbuka). Satu aturan untuk tab round
  /// Fixed/Grup + Gugur dan kartu Bagan. Tidak butuh jam, jadi tanpa `now`.
  bool canOpenScore(MatchGame m) => m.isScorable && (tournament.isFinished || m.roundNumber <= currentRound);

  /// Round dianggap selesai kalau tidak ada lagi match yang menunggu skor.
  bool isRoundComplete(int round) => matchesOfRound(round).every((m) => m.status != MatchStatus.pending);

  /// Round pertama yang belum selesai — batas navigasi linier mode Fixed.
  int get currentRound {
    for (var r = 1; r <= roundCount; r++) {
      if (!isRoundComplete(r)) return r;
    }
    return roundCount;
  }

  /// Catatan kunci round Fixed (U-5, logic.md §19.1): round terbesar sebelum [round] yang belum lengkap. Setelah ada
  /// match yang dikosongkan, round itu bisa jauh di belakang, jadi bukan selalu `round − 1`. null = round tidak
  /// terkunci (round berjalan atau sebelumnya) atau turnamen sudah diakhiri.
  int? lockedBy(int round) {
    if (tournament.isFinished || round <= currentRound) return null;
    for (var r = round - 1; r >= 1; r--) {
      if (!isRoundComplete(r)) return r;
    }
    return null;
  }

  int get playedMatchCount => matches.where((m) => m.status == MatchStatus.done || m.status == MatchStatus.wo).length;

  /// Jumlah round yang punya minimal satu match selesai/WO — "5 round · 10 match" di Peringkat final
  /// dan Bagikan (label p di tabel Label round).
  int get playedRoundCount => {
    for (final m in matches)
      if (m.status == MatchStatus.done || m.status == MatchStatus.wo) m.roundNumber,
  }.length;

  /// Peringkat "Final" (09c, 09f): sudah diakhiri, atau tidak ada lagi yang bisa dimainkan tanpa tindakan
  /// host — Fixed semua match terisi; Mixed waktu booking semua court habis (per jam [now]) dan round
  /// terakhir lengkap. Kembali "Sementara" setelah Lanjutkan turnamen.
  bool isFinal(DateTime now) {
    if (tournament.isFinished) return true;
    if (matches.isEmpty) return false;
    // Grup + Gugur (AC-G14): fase grup lengkap tetap Sementara sampai bagan dibuat dan dimainkan habis.
    if (config.isGroupKnockout) return hasBracket && matches.every((m) => m.status != MatchStatus.pending);
    return config.mode.isEndless
        ? courtsAvailableAt(now).isEmpty && isRoundComplete(roundCount)
        : matches.every((m) => m.status != MatchStatus.pending);
  }

  /// Seed undian pemain seri di generator Mixed. Diturunkan dari id turnamen (UUID acak yang memang
  /// tersimpan), jadi tetap sama setelah app ditutup tanpa kunci simpanan baru — dan simpanan lama
  /// langsung punya seed. FNV-1a 32-bit, bukan `String.hashCode` yang tidak dijamin sama antar platform;
  /// perkalian dengan prima 2^24 + 0x193 dipecah supaya tidak melewati 2^53 di web (angka JS).
  int get drawSeed {
    var hash = 0x811c9dc5;
    for (final unit in tournament.id.codeUnits) {
      hash ^= unit;
      hash = (((hash << 24) & 0xffffffff) + hash * 0x193) & 0xffffffff;
    }
    return hash;
  }

  MatchGame? matchById(String id) => matches.where((m) => m.id == id).firstOrNull;

  /// Pasangan Fixed sekarang, atau pasangan lama yang sudah diatur ulang (masih tercatat di match-nya).
  /// Id kosong = sisi gugur yang belum diketahui ([Pair.tbd]): bukan pasangan (logic.md §18.12 #6).
  Pair? pairById(String id) {
    if (id.isEmpty) return null;
    return config.fixedPairs?.where((p) => p.id == id).firstOrNull ??
        matches.expand((m) => [m.pair1, m.pair2]).where((p) => p.id == id).firstOrNull;
  }

  /// Fixed: pasangan yang anggotanya selalu main bersama — satu baris di Klasemen, Detail, dan poster. Pasangan yang
  /// diatur ulang sebelum round tambahan (04f) tidak termasuk; anggotanya, juga pemain yang tidak ikut lagi, tampil
  /// sendiri-sendiri dengan angkanya masing-masing (09g, keputusan host 2026-11-03).
  List<Pair> get standingPairs => [
    for (final pair in config.fixedPairs ?? const <Pair>[])
      if (matches.every(
        (m) => [m.pair1, m.pair2].every((side) => side.id == pair.id || !side.playerIds.any(pair.contains)),
      ))
        pair,
  ];

  String playerName(String id) => config.playerById(id)?.name ?? '?';

  Court courtById(String id) => config.courts.firstWhere((c) => c.id == id, orElse: () => config.courts.first);

  /// Menit yang sudah berjalan sejak turnamen dimulai, menurut jam sungguhan. Booking court dihitung dari jam
  /// mulainya, jadi round yang selesai lebih cepat dari durasinya menyisakan waktu untuk round tambahan.
  int elapsedMinutes(DateTime now) => max(0, now.difference(tournament.createdAt).inMinutes);

  /// Court yang sisa booking-nya pada [now] masih muat satu match penuh — dipakai round yang dibuat sekarang.
  List<Court> courtsAvailableAt(DateTime now) => [
    for (final c in config.courts)
      if (remainingBookingMinutes(c, now) >= config.matchDurationMinutes) c,
  ];

  /// Mode Mixed: round berikutnya baru boleh digenerate kalau skor round
  /// berjalan sudah lengkap dan masih ada court yang waktunya cukup.
  bool canGenerateNextRound(DateTime now) =>
      !tournament.isFinished &&
      (roundCount == 0 || isRoundComplete(roundCount)) &&
      courtsAvailableAt(now).isNotEmpty;

  /// Sisa waktu booking [court] pada [now], dari jam mulai court itu sendiri. Dijepit ≤ durasi booking: `startMinute` di
  /// depan jam HP (jam mundur, payload buatan) tidak boleh menggelembungkan sisa (logic.md 22.5.4).
  int remainingBookingMinutes(Court court, DateTime now) =>
      min(court.bookingDurationMinutes, max(0, court.endMinute - elapsedMinutes(now)));

  /// [court] ditambah [minutes]: `max(ujung booking, sekarang) + tambahan` (Lanjutkan 08c, detail court 08j–08k).
  /// Court yang sudah habis dipesan ulang mulai sekarang, jadi jendelanya ditulis ulang ("21.04–22.04").
  Court extendedBy(Court court, int minutes, DateTime now) => remainingBookingMinutes(court, now) > 0
      ? court.copyWith(bookingDurationMinutes: court.bookingDurationMinutes + minutes)
      : court.copyWith(startMinute: elapsedMinutes(now), bookingDurationMinutes: minutes);

  /// Round yang sedang berjalan, tempat hitung mundur sisa booking tampil (strip court, subjudul Input Skor):
  /// Mixed round terakhir, Fixed round yang sedang dibuka. Null setelah diakhiri.
  int? get runningRound {
    if (tournament.isFinished || matches.isEmpty) return null;
    return config.mode.isEndless ? roundCount : currentRound;
  }

  /// Mixed dan Mexicano: Kelola court (menu ⋯) ada selama turnamen belum diakhiri.
  bool get canManageCourts => config.mode.isEndless && !tournament.isFinished;

  /// Hapus court (detail court, 08h): hanya court bernomor terakhir — nomor court = urutannya, menghapus court di
  /// tengah menggeser nomor court lain, termasuk di match lama — yang belum punya match selesai/WO, dan bukan
  /// satu-satunya court.
  bool canRemoveCourt(String courtId) =>
      canManageCourts &&
      config.courts.length > 1 &&
      config.courts.last.id == courtId &&
      !matches.any((m) => m.courtId == courtId && (m.status == MatchStatus.done || m.status == MatchStatus.wo)) &&
      // Round yang isinya hanya match di court ini dibatalkan lewat "Batalkan R…", bukan lewat hapus court.
      matchesOfRound(roundCount).any((m) => m.courtId != courtId);

  /// Court baru dari Kelola court: nama kosong = "Court n", booking mulai sekarang ([now]).
  Court newCourt({
    required String id,
    required String name,
    required int colorIndex,
    required int bookingMinutes,
    required DateTime now,
  }) => Court(
    id: id,
    name: name.trim().isEmpty ? 'Court ${config.courts.length + 1}' : name.trim(),
    colorIndex: colorIndex,
    bookingDurationMinutes: bookingMinutes,
    startMinute: elapsedMinutes(now),
  );

  /// [court] menggantikan court ber-id sama, atau ditambahkan di akhir (nomornya berikutnya).
  ActiveTournament withCourt(Court court) {
    final courts = config.courts;
    final replace = courts.any((c) => c.id == court.id);
    return copyWith(
      tournament: tournament.copyWith(
        config: config.copyWith(
          courts: replace ? [for (final c in courts) c.id == court.id ? court : c] : [...courts, court],
        ),
      ),
    );
  }

  /// Pratinjau detail court: panjang booking [hours] jam. Court yang masih berjalan tetap memakai jam mulainya; yang
  /// sudah habis (stepper mulai 0) dipesan ulang mulai sekarang, sama dengan Lanjutkan.
  Court withBookingHours(Court court, int hours, DateTime now) {
    if (remainingBookingMinutes(court, now) > 0) return court.copyWith(bookingDurationMinutes: hours * 60);
    return hours == 0 ? court : court.copyWith(startMinute: elapsedMinutes(now), bookingDurationMinutes: hours * 60);
  }

  /// Round yang masih muat di tiap court (urutan `config.courts`) kalau court ditambah [extraMinutes] (per court id):
  /// ⌊(sisa booking + tambahan) ÷ durasi⌋. Satu-satunya rumus; dipakai [capacityAhead] (Mixed) dan rencana round
  /// tambahan Fixed (`RoundRobinGenerator.extraRounds`, `SparingFixedGenerator.extraRounds`).
  ///
  /// Dijepit ke sisa nomor round yang masih bisa disimpan (1000 − round terbesar sekarang, ≥ 0): round di atas 1000
  /// tidak terbaca lagi (`canEncode`), jadi Tambah round pada payload buatan tidak boleh menghasilkannya.
  List<int> roundsLeftPerCourt(DateTime now, [Map<String, int> extraMinutes = const {}]) => [
    for (final c in config.courts)
      min(
        max(0, TournamentConfig.maxRoundNumber - matches.fold(0, (top, m) => max(top, m.roundNumber))),
        (remainingBookingMinutes(c, now) + (extraMinutes[c.id] ?? 0)) ~/ config.matchDurationMinutes,
      ),
  ];

  /// Court di round tambahan pertama dan round tambahan ke-r (1 = pertama) saat jumlahnya berkurang, untuk baris
  /// "n court, berkurang mulai R…" sheet Tambah round (06w, 14n) dan Lanjutkan (08c, [capacityAhead]). Hanya round yang masih dalam booking ([roundsLeft],
  /// maks [rounds]) yang dihitung; sesudahnya = "lewat booking". [activeAt] mengubah jumlah court yang muat jadi court
  /// yang dipakai (sparing: C'); default apa adanya.
  static ({int courts, int? fewerFrom}) courtsAhead(
    List<int> roundsLeft,
    int rounds, [
    int Function(int courts)? activeAt,
  ]) {
    int at(int r) {
      final n = roundsLeft.where((k) => k >= r).length;
      return activeAt == null ? n : activeAt(n);
    }

    final courts = at(1);
    final fit = roundsLeft.fold(0, max);
    for (var r = 2; r <= rounds && r <= fit; r++) {
      if (at(r) < courts) return (courts: courts, fewerFrom: r);
    }
    return (courts: courts, fewerFrom: null);
  }

  /// Perkiraan round & match yang masih muat kalau tiap court ditambah [extraMinutes] (per court id),
  /// untuk sheet Lanjutkan turnamen (08c). Round jalan selama masih ada satu court, jadi jumlah round
  /// cuma mengikuti court terpanjang — jumlah match-lah yang mencerminkan tambahan di tiap court.
  ///
  /// [courts] = court yang main di round pertama sesudah [roundCount]. [fewerCourtsFrom] = round ke-r
  /// (1 = round pertama tambahan) saat salah satu court itu habis di tengah, null kalau tidak ada; court
  /// yang sejak awal tidak dapat tambahan tidak dihitung "berkurang". [matchesPerRound] = batas dari
  /// jumlah pemain aktif (⌊pemain ÷ 4⌋; sparing `min(⌊n1 ÷ 2⌋, ⌊n2 ÷ 2⌋)`, jadi tiap round = C' sparing).
  ({int rounds, int matches, int courts, int? fewerCourtsFrom, int matchesPerRound}) capacityAhead(
    DateTime now, [
    Map<String, int> extraMinutes = const {},
  ]) {
    final perCourt = roundsLeftPerCourt(now, extraMinutes);
    final (club1, club2) = activePlayersByClub;
    final matchesPerRound = config.isSparing
        ? sparingActiveCourts(club1: club1.length, club2: club2.length)
        : activePlayers.length ~/ 4;
    var rounds = 0, matches = 0;
    for (var r = 1; ; r++) {
      final courts = perCourt.where((n) => n >= r).length;
      if (courts == 0) break;
      rounds = r;
      matches += min(courts, matchesPerRound);
    }
    final ahead = courtsAhead(perCourt, rounds);
    return (
      rounds: rounds,
      matches: matches,
      courts: ahead.courts,
      fewerCourtsFrom: ahead.fewerFrom,
      matchesPerRound: matchesPerRound,
    );
  }

  /// Grup + Gugur: bagan sudah dibuat (ada match gugur).
  bool get hasBracket => matches.any((m) => m.phase is KnockoutPhase);

  /// Grup + Gugur: skor fase grup dikunci begitu bagan dibuat (GU6).
  bool isGroupKnockoutLocked(MatchGame m) => hasBracket && m.phase is GroupPhase;

  /// Grup + Gugur: "Buat bagan" tersedia setelah semua match grup Selesai/WO, sebelum bagan, belum diakhiri (AC-G6).
  bool get canCreateBracket =>
      config.isGroupKnockout &&
      !hasBracket &&
      !tournament.isFinished &&
      matches.any((m) => m.phase is GroupPhase) &&
      matches.every((m) => m.phase is! GroupPhase || m.status == MatchStatus.done || m.status == MatchStatus.wo);

  /// Grup + Gugur: match fase grup yang masih Belum, semua round grup ("Buat bagan · tunggu N", C-17).
  int get pendingGroupMatches => matches.where((m) => m.phase is GroupPhase && m.status == MatchStatus.pending).length;

  /// Grup + Gugur: tombol "Buat bagan" tampil mati menunggu [pendingGroupMatches] (20b). Tidak pernah bersamaan dengan
  /// [canCreateBracket]: yang satu butuh match grup Belum, yang lain butuh semuanya Selesai/WO.
  bool get waitsForBracket =>
      config.isGroupKnockout && !hasBracket && !tournament.isFinished && pendingGroupMatches > 0;

  /// Fixed: round tambahan (06v, `RoundRobinGenerator.extraRounds`) boleh dibuat setelah semua match terisi, selama
  /// belum diakhiri.
  bool get canAddRounds =>
      config.mode == PartnerMode.fixed &&
      !config.isGroupKnockout && // tanpa Tambah round (PRD 16.2)
      !tournament.isFinished &&
      matches.isNotEmpty &&
      matches.every((m) => m.status != MatchStatus.pending);

  /// Mixed dan Mexicano: turnamen yang sudah diakhiri atau kehabisan waktu booking
  /// bisa dilanjutkan dengan menambah jam court.
  bool canResume(DateTime now) => config.mode.isEndless && (tournament.isFinished || courtsAvailableAt(now).isEmpty);

  /// Mixed dan Mexicano: round terakhir boleh dibatalkan (dihapus) selama belum ada
  /// satu skor pun, mis. pemain baru datang dan ingin langsung main. R1 tidak
  /// pernah — turnamen tanpa round tidak punya layar jadwal.
  bool get canCancelLastRound =>
      config.mode.isEndless &&
      !tournament.isFinished &&
      roundCount > 1 &&
      matchesOfRound(roundCount).every((m) => m.status == MatchStatus.pending);

  ActiveTournament copyWith({
    Tournament? tournament,
    Map<int, String>? byes,
    Map<int, List<String>>? resting,
    Set<String>? withdrawn,
    int? extraPutaran,
    Map<int, List<String>>? restingPairs,
  }) => ActiveTournament(
    tournament: tournament ?? this.tournament,
    byePairIdByRound: byes ?? byePairIdByRound,
    restingPlayerIdsByRound: resting ?? restingPlayerIdsByRound,
    withdrawnPlayerIds: withdrawn ?? withdrawnPlayerIds,
    extraPutaran: extraPutaran ?? this.extraPutaran,
    restingPairIdsByRound: restingPairs ?? restingPairIdsByRound,
  );
}
