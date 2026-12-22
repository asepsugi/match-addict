import '../../models/models.dart';
import '../schedule/knockout_bracket.dart';
import '../storage/tournament_codec.dart';
import 'live_relay.dart' show CoHostEntry;

/// Aturan murni Co-host 3.11.0 (logic.md §22): hasil commit, bentrok, wewenang, cek sempit payload relay, dan baris
/// dialog serah host. Tanpa Flutter/Riverpod; controller dan layar hanya memakai hasilnya.

// ---------------------------------------------------------------------------------------------------------------------
// 22.4 CommitAction · CommitResult

/// Apa yang sedang dikerjakan sebuah commit; dioper mutator (bukan layar) supaya bentrok bisa dijawab tepat (22.5.2).
sealed class CommitAction {
  const CommitAction();

  /// Skor / WO / Kosongkan / Hapus WO match [matchId]; [openedAs] = match saat Input Skor atau sheet WO dibuka.
  const factory CommitAction.score(String matchId, MatchGame openedAs) = ScoreCommit;

  /// Buat R[round].
  const factory CommitAction.nextRound(int round) = NextRoundCommit;

  /// Sisanya, termasuk Akhiri (keputusan 169: R6 biasa, tidak mencabut co-host).
  const factory CommitAction.other() = OtherCommit;
}

final class ScoreCommit extends CommitAction {
  final String matchId;
  final MatchGame openedAs;
  const ScoreCommit(this.matchId, this.openedAs);
}

final class NextRoundCommit extends CommitAction {
  final int round;
  const NextRoundCommit(this.round);
}

final class OtherCommit extends CommitAction {
  const OtherCommit();
}

/// Hasil `_commit` (22.4).
sealed class CommitResult {
  const CommitResult();

  static const saved = CommitSaved();
  static const invalid = CommitInvalid();
  static const busy = CommitBusy();
  static const offline = CommitOffline();
  static const tooLarge = CommitTooLarge();
  static const revoked = CommitRevoked();
  static const dead = CommitDead();
  static const needPin = CommitNeedPin();
  static const versionMismatch = CommitVersionMismatch();
  static const gone = CommitGone();

  /// Ditolak karena data sudah berubah di HP lain; [outcome] = apa yang dilakukan layar (22.5.2).
  const factory CommitResult.stale(ConflictOutcome outcome) = CommitStale;
}

final class CommitSaved extends CommitResult {
  const CommitSaved();
}

/// Mutator menolak, atau `canEncode` false.
final class CommitInvalid extends CommitResult {
  const CommitInvalid();
}

/// Masih ada commit berjalan (I-CH2).
final class CommitBusy extends CommitResult {
  const CommitBusy();
}

final class CommitStale extends CommitResult {
  final ConflictOutcome outcome;
  const CommitStale(this.outcome);
}

final class CommitOffline extends CommitResult {
  const CommitOffline();
}

final class CommitTooLarge extends CommitResult {
  const CommitTooLarge();
}

final class CommitRevoked extends CommitResult {
  const CommitRevoked();
}

final class CommitDead extends CommitResult {
  const CommitDead();
}

final class CommitNeedPin extends CommitResult {
  const CommitNeedPin();
}

final class CommitVersionMismatch extends CommitResult {
  const CommitVersionMismatch();
}

final class CommitGone extends CommitResult {
  const CommitGone();
}

// ---------------------------------------------------------------------------------------------------------------------
// 22.5.2 ConflictOutcome

/// Status, skor per set, pihak kalah WO + alasannya, dan id pemain kedua sisi sama. Tukar pemain = berubah. [b] null
/// (match hilang) = berubah.
bool matchUnchanged(MatchGame a, MatchGame? b) {
  if (b == null) return false;
  if (a.status != b.status || a.woLoserPairId != b.woLoserPairId || a.woReason != b.woReason) return false;
  if (a.sets.length != b.sets.length) return false;
  for (var i = 0; i < a.sets.length; i++) {
    if (a.sets[i].side1 != b.sets[i].side1 || a.sets[i].side2 != b.sets[i].side2) return false;
  }
  return a.pair1.player1Id == b.pair1.player1Id &&
      a.pair1.player2Id == b.pair1.player2Id &&
      a.pair2.player1Id == b.pair2.player1Id &&
      a.pair2.player2Id == b.pair2.player2Id;
}

/// Label match di teks bentrok: kode UI babak untuk match gugur ("SF1", "Final"), selain itu nama court. Memakai helper
/// yang sama dengan Input Skor / sheet WO (`KnockoutBracket.code`, `ActiveTournament.courtById`).
String _matchLabel(ActiveTournament a, MatchGame m) => switch (m.phase) {
  final KnockoutPhase p => KnockoutBracket.code(p),
  _ => a.courtById(m.courtId).name,
};

/// Label match di [latest]; kalau hilang, dari [base] (court-nya masih ada di sana).
String _lostLabel(String matchId, MatchGame openedAs, ActiveTournament latest, ActiveTournament base) {
  final now = latest.matchById(matchId);
  return now != null ? _matchLabel(latest, now) : _matchLabel(base, base.matchById(matchId) ?? openedAs);
}

/// Apa yang dilakukan layar setelah tulisan ditolak (412) dan data terbaru sudah dimuat (22.5.2, 19.4 a).
sealed class ConflictOutcome {
  const ConflictOutcome();

  /// Tabel 22.5.2. [latest] = turnamen terbaru dari relay; [base] = turnamen saat commit dimulai. Match yang hilang
  /// dari [latest] dilabeli dari [base]: Hapus court membuang match dan court-nya, jadi `latest.courtById` jatuh ke
  /// court pertama.
  factory ConflictOutcome.after(CommitAction action, ActiveTournament latest, ActiveTournament base) =>
      switch (action) {
        ScoreCommit(:final matchId, :final openedAs) =>
          matchUnchanged(openedAs, latest.matchById(matchId))
              ? const KeepOpen()
              : MatchChanged(_lostLabel(matchId, openedAs, latest, base)),
        NextRoundCommit(:final round) => latest.roundCount >= round ? RoundExists(round) : const ConflictRetry(),
        OtherCommit() => const ConflictRetry(),
      };
}

/// Layar tetap terbuka dengan isian: "Data diperbarui · simpan lagi" (24y).
final class KeepOpen extends ConflictOutcome {
  const KeepOpen();
}

/// Tutup ke Jadwal: "[label] sudah diubah di HP lain" (24x).
final class MatchChanged extends ConflictOutcome {
  final String label;
  const MatchChanged(this.label);

  @override
  bool operator ==(Object other) => other is MatchChanged && other.label == label;

  @override
  int get hashCode => label.hashCode;

  @override
  String toString() => 'MatchChanged($label)';
}

/// Jadwal pindah ke R[round]: "R5 sudah dibuat di HP lain" (24z).
final class RoundExists extends ConflictOutcome {
  final int round;
  const RoundExists(this.round);

  @override
  bool operator ==(Object other) => other is RoundExists && other.round == round;

  @override
  int get hashCode => round.hashCode;

  @override
  String toString() => 'RoundExists($round)';
}

/// Sheet/dialog tertutup: "Data diperbarui · ulangi" (24aa).
final class ConflictRetry extends ConflictOutcome {
  const ConflictRetry();
}

// ---------------------------------------------------------------------------------------------------------------------
// 19.2 Wewenang

enum CoHostRole { host, coHost }

/// Baris tabel PRD 19.2 (Sparing mengikuti mesinnya; mode tidak mempengaruhi wewenang, hanya tombol yang tampil).
enum CoHostAction {
  score, // isi / perbarui skor, WO, ubah WO
  clearScore, // Kosongkan skor, Hapus WO
  flipWinner, // dialog ganti pemenang gugur (GU11)
  nextRound,
  cancelRound,
  swapPlayer,
  createBracket,
  playoffFormat,
  addRounds, // Tambah round + Atur pasangan
  managePlayers,
  manageCourts,
  addHours,
  finish, // Akhiri turnamen
  resume, // Lanjutkan dari Jadwal
  startNew, // Hapus & mulai baru / Mulai turnamen yang menimpa (efeknya beda: [CoHostRules.startNewEffect])
  handOver, // menunjuk host baru
  finishInShare, // Selesai di Bagikan
  invite, // undang / cabut co-host
  stopLive, // Hentikan live
  viewLiveLink, // lihat link, Bagikan link
  viewAndShare, // Klasemen, Detail, Bagikan poster + caption
  howItWorks,
}

/// Efek "Hapus & mulai baru" (keputusan 166, 170, 174, 175).
enum StartNewEffect {
  /// Host, ada co-host yang bisa ditunjuk dan online: serah host (19.3a).
  handOver,

  /// Host tanpa yang bisa ditunjuk: turnamen dibuang dan semua co-host dicabut.
  discardAndRevokeAll,

  /// Co-host: "Keluar & mulai baru", hanya memutus HP itu; turnamen host tidak tersentuh.
  leaveOnly,
}

abstract final class CoHostRules {
  /// Aksi di luar wewenang tidak tampil di HP co-host (bukan tampil mati), PRD C10.
  static bool allows(CoHostRole role, CoHostAction action) {
    if (role == CoHostRole.host) return true;
    return switch (action) {
      CoHostAction.handOver || CoHostAction.finishInShare || CoHostAction.invite || CoHostAction.stopLive => false,
      _ => true,
    };
  }

  /// Efek [CoHostAction.startNew]. [canHandOver] = ada co-host yang bisa ditunjuk dan relay terjangkau (22.8a).
  static StartNewEffect startNewEffect(CoHostRole role, {required bool canHandOver}) => switch (role) {
    CoHostRole.coHost => StartNewEffect.leaveOnly,
    CoHostRole.host => canHandOver ? StartNewEffect.handOver : StartNewEffect.discardAndRevokeAll,
  };
}

// ---------------------------------------------------------------------------------------------------------------------
// Versi

final _versionPattern = RegExp(r'^(\d+)\.(\d+)\.(\d+)$');

/// `MAJOR.MINOR` sama; PATCH boleh beda. Bentuk selain `\d+.\d+.\d+` = tidak sama.
bool sameMinor(String? a, String? b) {
  final x = a == null ? null : _versionPattern.firstMatch(a);
  final y = b == null ? null : _versionPattern.firstMatch(b);
  return x != null && y != null && x.group(1) == y.group(1) && x.group(2) == y.group(2);
}

// ---------------------------------------------------------------------------------------------------------------------
// 22.5.3 RemoteCheck

enum RemoteInvalidKind {
  /// Decode null atau `canEncode` false (termasuk batas ukuran 22.5.4).
  unreadable,
  otherTournament,
  otherVersion,
  otherCreatedAt,
}

sealed class RemoteVerdict {
  const RemoteVerdict();
}

final class RemoteOk extends RemoteVerdict {
  final ActiveTournament decoded;
  const RemoteOk(this.decoded);
}

final class RemoteInvalid extends RemoteVerdict {
  final RemoteInvalidKind kind;
  const RemoteInvalid(this.kind);

  @override
  bool operator ==(Object other) => other is RemoteInvalid && other.kind == kind;

  @override
  int get hashCode => kind.hashCode;

  @override
  String toString() => 'RemoteInvalid($kind)';
}

/// Cek sempit C13 (keputusan 169): langkah 2–5 22.5.3. **Bukan** guard isi: pemain, court, config, `isFinished`, `bye`,
/// round boleh berubah, dan `by` tidak dilihat. Langkah 1 (amplop) ada di `LiveEnvelope`.
abstract final class RemoteCheck {
  /// [current] = versi sah terakhir di HP ini (null saat klaim serah: langkah 5 dilewati). [tournamentId] = turnamen
  /// yang dilihat/diikuti (`LiveSession.tournamentId`), bawaannya id [current]; keduanya null = langkah 3 dilewati.
  /// [appVersion] = `MAJOR.MINOR.PATCH` app ini.
  static RemoteVerdict verdict(ActiveTournament? current, String? payload, String appVersion, {String? tournamentId}) {
    final decoded = TournamentCodec.decode(payload);
    if (decoded == null || !TournamentCodec.canEncode(decoded)) {
      return const RemoteInvalid(RemoteInvalidKind.unreadable);
    }
    final expectedId = tournamentId ?? current?.tournament.id;
    if (expectedId != null && decoded.tournament.id != expectedId) {
      return const RemoteInvalid(RemoteInvalidKind.otherTournament);
    }
    if (!sameMinor(TournamentCodec.appVersionOf(payload), appVersion)) {
      return const RemoteInvalid(RemoteInvalidKind.otherVersion);
    }
    if (current != null && decoded.tournament.createdAt != current.tournament.createdAt) {
      return const RemoteInvalid(RemoteInvalidKind.otherCreatedAt);
    }
    return RemoteOk(decoded);
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// 22.8a HandoverRules

/// Satu baris dialog serah host. [disabledReason] null = bisa dipilih.
class HandoverRow {
  final int slot;
  final String id;
  final String? disabledReason;
  const HandoverRow({required this.slot, required this.id, this.disabledReason});

  bool get enabled => disabledReason == null;

  @override
  bool operator ==(Object other) =>
      other is HandoverRow && other.slot == slot && other.id == id && other.disabledReason == disabledReason;

  @override
  int get hashCode => Object.hash(slot, id, disabledReason);

  @override
  String toString() => 'HandoverRow($slot, $id, $disabledReason)';
}

abstract final class HandoverRules {
  static const activeReason = 'Ada turnamen aktif';
  static const versionReason = 'Versi app beda';

  /// Baris dialog dari amplop terakhir: `dead` atau `!ready` tidak tampil; `active` mati "Ada turnamen aktif"; `app`
  /// beda MAJOR.MINOR (atau belum diketahui) mati "Versi app beda"; sisanya bisa dipilih. Urut slot.
  static List<HandoverRow> rows(List<CoHostEntry> cohosts, String appVersion) {
    final rows = <HandoverRow>[
      for (final c in cohosts)
        if (!c.dead && c.ready)
          HandoverRow(
            slot: c.slot,
            id: c.id,
            disabledReason: c.active
                ? activeReason
                : !sameMinor(c.app, appVersion)
                ? versionReason
                : null,
          ),
    ];
    rows.sort((a, b) => a.slot.compareTo(b.slot));
    return rows;
  }
}
