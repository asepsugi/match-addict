import '../../models/models.dart';

/// Batas ukuran turnamen (logic.md 22.5.4, security #3). Lewat batas = bentuk yang tidak pernah ditulis penulis sah mana
/// pun, jadi dianggap rusak oleh `TournamentCodec.decode` dan `canEncode`. Angka final dari temuan dba CH-0b
/// (docs/data.md → "Batas ukuran 22.5.4").
class TournamentLimits {
  const TournamentLimits._();

  /// Pemain aktif (`players` − `withdrawn`).
  static const maxActivePlayers = TournamentConfig.maxPlayers;

  /// Semua pemain di `config.players`, termasuk yang sudah keluar. Mixed bisa keluar + tambah berulang tanpa batas
  /// struktural sampai 3.10, jadi batas bacanya longgar; penjaga penulis ([maxPlayersToAdd]) separuhnya.
  static const maxTotalPlayers = 128;

  /// Tambah pemain / Tambah round tidak tersedia kalau pemain total sudah segini (A-7): simpanan lama 65–128 tetap
  /// terbaca, hanya penambahan yang mati.
  static const maxPlayersToAdd = 64;

  static const maxCourts = TournamentConfig.maxCourts;

  /// `maxPlayers` ÷ 2.
  static const maxMatchesPerRound = TournamentConfig.maxPlayers ~/ 2;

  /// Panjang nama (turnamen, pemain, court, klub) dalam unit UTF-16 (`String.length`). Formatter nama turnamen menghitung
  /// grapheme, jadi `length` nama sah bisa jauh di atas 40 (40 × 👨🏻‍👩🏻‍👧🏻‍👦🏻 = 760).
  static const maxNameUnits = 1000;

  /// Satu tahun, dalam menit.
  static const maxBookingMinutes = 525600;

  /// Seratus tahun: turnamen berumur > 1 tahun atau jam HP salah saat dibuat sah, makanya tanpa batas gabungan dengan
  /// booking.
  static const maxStartMinute = 52560000;

  /// Panjang `MabarColors.courtPalette` (dijaga test; services tidak meng-import core).
  static const courtColors = 10;

  /// Rentang tahun `createdAt`: lantai 1969 (bukan 2000) karena HP dengan RTC mati menulis 1970 (1969 di zona negatif).
  static const minCreatedYear = 1969;
  static const maxCreatedYear = 9999;

  static const maxSetsPerMatch = 5;
  static const maxSetSide = 999;

  static const minMatchDurationMinutes = 1;
  static const maxMatchDurationMinutes = 1440;

  /// Memotong [s] di [max] unit UTF-16 tanpa membelah pasangan surrogate (potongan di tengah pasangan mundur satu unit).
  static String clip(String s, int max) {
    if (s.length <= max) return s;
    var end = max;
    if (end > 0 && _isHighSurrogate(s.codeUnitAt(end - 1))) end--;
    return s.substring(0, end);
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;

  static bool _side(int v) => v >= 0 && v <= maxSetSide;

  /// `fixedPairs`: tidak lebih banyak pasangan dari separuh pemain, anggota unik dan terdaftar, id pasangan unik.
  static bool _pairsWithin(TournamentConfig config) {
    final pairs = config.fixedPairs;
    if (pairs == null) return true;
    if (pairs.length * 2 > config.players.length) return false;
    final playerIds = {for (final p in config.players) p.id};
    final members = [for (final p in pairs) ...p.playerIds];
    return members.toSet().length == members.length &&
        members.every(playerIds.contains) &&
        pairs.map((p) => p.id).toSet().length == pairs.length;
  }

  /// Semua tabel 22.5.4. Total (tidak melempar), murah: satu lintasan atas tiap daftar.
  static bool within(Tournament t, Set<String> withdrawn) {
    final config = t.config;
    if (config.players.length > maxTotalPlayers || config.courts.length > maxCourts) return false;
    if (config.players.where((p) => !withdrawn.contains(p.id)).length > maxActivePlayers) return false;
    if (config.matchDurationMinutes < minMatchDurationMinutes ||
        config.matchDurationMinutes > maxMatchDurationMinutes) {
      return false;
    }
    if ((config.name?.length ?? 0) > maxNameUnits) return false;
    if (config.players.any((p) => p.name.length > maxNameUnits)) return false;
    if (config.clubs?.any((c) => c.name.length > maxNameUnits) ?? false) return false;
    for (final c in config.courts) {
      if (c.colorIndex < 0 ||
          c.colorIndex >= courtColors ||
          c.name.length > maxNameUnits ||
          c.bookingDurationMinutes < 0 ||
          c.bookingDurationMinutes > maxBookingMinutes ||
          c.startMinute < 0 ||
          c.startMinute > maxStartMinute) {
        return false;
      }
    }
    if (t.createdAt.year < minCreatedYear || t.createdAt.year > maxCreatedYear) return false;
    if (!config.format.isValid) return false;
    if (!_pairsWithin(config)) return false;
    final perRound = <int, int>{};
    var previous = 0;
    for (final m in t.matches) {
      if (m.roundNumber < 1 || m.roundNumber > TournamentConfig.maxRoundNumber) return false;
      // Semua penulis menambah di ujung atau memetakan di tempat, jadi nomor round tidak pernah turun.
      if (m.roundNumber < previous) return false;
      previous = m.roundNumber;
      if (m.sets.length > maxSetsPerMatch || m.sets.any((s) => !_side(s.side1) || !_side(s.side2))) return false;
      if ((perRound[m.roundNumber] = (perRound[m.roundNumber] ?? 0) + 1) > maxMatchesPerRound) return false;
    }
    return true;
  }
}
