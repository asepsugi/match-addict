import 'package:hive/hive.dart';

import '../../models/models.dart';
import '../live/live_relay.dart';
import 'last_settings.dart';
import 'tournament_store.dart';

/// Simpanan HP co-host (logic.md 22.6, 22.7): controller melihat store kosong (`loadActive()` null, tulisan dibuang),
/// box Hive HP itu hanya dibaca untuk bendera "punya turnamen berjalan" ([ownHasRunning]); klaim serah = CH-13.
///
/// Turunan [TournamentStore.memory] dengan semua tulisan publik dikosongkan: Hive 2.2.3 web tidak punya mode baca saja,
/// jadi "baca saja" = store ini tidak pernah memegang box untuk ditulis. Method tulis baru di [TournamentStore] yang
/// lupa di-override di sini tetap jatuh ke memori, bukan ke Hive (AC-CH3).
class CoHostStore extends TournamentStore {
  Box<String>? _box;
  final Future<Box<String>> Function() _open;

  /// [box] null = Hive gagal dibuka (mode privat/kuota), app jalan dengan memori: [canPromote] false. [open] membuka
  /// box yang sama lagi untuk [reopen]; bawaan `Hive.openBox`, di test box pencatat.
  CoHostStore(Box<String>? box, {Future<Box<String>> Function()? open})
    : _box = box,
      _open = open ?? (() => Hive.openBox<String>(TournamentStore.boxName)),
      super.memory();

  /// Box Hive benar terbuka (dba (d)). False → klaim serah langsung R18 `invalid` tanpa tulisan: memori tidak pernah
  /// gagal menulis, jadi host baru akan kehilangan turnamen saat tab ditutup.
  bool get canPromote => _box != null;

  /// Pembaca Hive HP ini; privat supaya tidak ada jalan tulis dari luar (security #3). Jalur tulis klaim dibuat CH-13.
  TournamentStore? get _reader => _box == null ? null : TournamentStore(_box!);

  /// "Simpanan browser ini punya turnamen berjalan" (R13/R14 `active`, 22.8a langkah 1): slot aktif berisi turnamen
  /// yang belum diakhiri.
  bool ownHasRunning() {
    final active = _reader?.loadActive();
    return active != null && !active.tournament.isFinished;
  }

  /// Hive web memuat box utuh saat dibuka dan tidak melihat tulisan tab lain (dba (c)): ditutup lalu dibuka lagi tepat
  /// sebelum klaim. Gagal membuka lagi = fallback memori ([canPromote] false), turnamen HP itu tetap tidak tersentuh.
  Future<void> reopen() async {
    final box = _box;
    if (box == null) return;
    _box = null;
    try {
      await box.close();
      _box = await _open();
    } catch (_) {
      _box = null;
    }
  }

  // ---- tulisan dibuang (22.6): tidak ada kunci yang ditulis sebelum klaim --------------------------------------------

  @override
  Future<void> saveLastSettings(SportType sport, LastSettings settings) async {}

  @override
  Future<void> saveActive(ActiveTournament active) async {}

  @override
  Future<void> saveLive(LiveSession? session) async {}

  @override
  Future<void> saveLiveTrash(List<({String code, String token})> entries) async {}

  @override
  Future<void> saveClaimUndo(ClaimUndo undo) async {}

  @override
  Future<void> clearClaimUndo() async {}

  @override
  Future<void> clearActive() async {}

  @override
  Future<void> saveLastFinished(ActiveTournament? last) async {}

  @override
  Future<void> archiveActive(ActiveTournament active) async {}
}

/// U-CH25: link co-host yang dibuka di browser host live itu (host baru setelah serah) → boot sebagai host, bukan
/// co-host. Syarat: `live.code` = kode link, bukan sesi `claim`, dan turnamennya ada di slot aktif atau terakhir.
bool hostsLive(TournamentStore store, String code) {
  final live = store.loadLive();
  if (live == null || live.code != code || live.claim) return false;
  return store.loadActive()?.tournament.id == live.tournamentId ||
      store.loadLastFinished()?.tournament.id == live.tournamentId;
}
