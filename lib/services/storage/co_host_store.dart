import 'package:hive/hive.dart';

import '../../models/models.dart';
import '../live/live_relay.dart';
import '../live/sha256.dart';
import 'last_settings.dart';
import 'tournament_codec.dart';
import 'tournament_store.dart';

/// Simpanan HP co-host (logic.md 22.6, 22.7): controller melihat store kosong (`loadActive()` null, tulisan dibuang),
/// box Hive HP itu hanya dibaca untuk bendera "punya turnamen berjalan" ([ownHasRunning]). Satu-satunya jalur tulis
/// sebelum promosi = klaim serah 22.8a ([writeClaim], [undoClaim], [confirmClaim], [resolveClaim]); setelah
/// [promote] store ini = simpanan host biasa di box yang sama.
///
/// Turunan [TournamentStore.memory] dengan semua tulisan publik dikosongkan: Hive 2.2.3 web tidak punya mode baca saja,
/// jadi "baca saja" = store ini tidak pernah memegang box untuk ditulis. Method tulis baru di [TournamentStore] yang
/// lupa di-override di sini tetap jatuh ke memori, bukan ke Hive (AC-CH3).
class CoHostStore extends TournamentStore {
  Box<String>? _box;
  final Future<Box<String>> Function() _open;

  /// Simpanan Hive setelah klaim serah sukses (22.8a langkah 5): semua baca/tulis diteruskan ke sini.
  TournamentStore? _promoted;

  /// [box] null = Hive gagal dibuka (mode privat/kuota), app jalan dengan memori: [canPromote] false. [open] membuka
  /// box yang sama lagi untuk [reopen]; bawaan `Hive.openBox`, di test box pencatat.
  CoHostStore(Box<String>? box, {Future<Box<String>> Function()? open})
    : _box = box,
      _open = open ?? (() => Hive.openBox<String>(TournamentStore.boxName)),
      super.memory();

  /// Box Hive benar terbuka (dba (d)). False → klaim serah langsung R18 `invalid` tanpa tulisan: memori tidak pernah
  /// gagal menulis, jadi host baru akan kehilangan turnamen saat tab ditutup.
  bool get canPromote => _box != null;

  /// Pembaca Hive HP ini; privat supaya tidak ada jalan tulis dari luar (security #3). Tulisan sebelum promosi hanya
  /// lewat method klaim di bawah.
  TournamentStore? get _reader => _box == null ? null : TournamentStore(_box!);

  bool get promoted => _promoted != null;

  static bool _running(TournamentStore hive) {
    if (hive.snapshotForClaim().active == null) return false;
    final active = hive.loadActive();
    return active == null || !active.tournament.isFinished;
  }

  /// Sama dengan [ownHasRunning] untuk simpanan Hive biasa (browser luar link `#/host/…`, 22.8b).
  static bool ownHasRunningIn(TournamentStore hive) => _running(hive);

  /// "Simpanan browser ini punya turnamen berjalan" (R13/R14 `active`, 22.8a langkah 1): slot aktif berisi turnamen
  /// yang belum diakhiri.
  /// Kunci `active` yang ada tapi tak terbaca dihitung berjalan (security #4): klaim tidak boleh menimpanya.
  bool ownHasRunning() {
    final reader = _reader;
    if (reader == null) return false;
    return _running(reader);
  }

  /// Hive web memuat box utuh saat dibuka dan tidak melihat tulisan tab lain (dba (c)): ditutup lalu dibuka lagi tepat
  /// sebelum klaim. Gagal membuka lagi = fallback memori ([canPromote] false), turnamen HP itu tetap tidak tersentuh.
  Future<void> reopen() async {
    final box = _box;
    // Setelah promosi box dipakai store host; tidak ada klaim lagi yang perlu membaca ulang.
    if (box == null || _promoted != null) return;
    _box = null;
    try {
      await box.close();
      _box = await _open();
    } catch (_) {
      _box = null;
    }
  }

  // ---- klaim serah (22.8a langkah 4–6) ----------------------------------------------------------------------------

  /// Langkah 4: box dibuka ulang, cek turnamen berjalan diulang, lalu `await` berurutan `claimUndo` → `lastFinished`
  /// (turnamen HP ini yang sudah diakhiri, kalau ada) → [live] (`claim: true`) → `active` = [claimed]. Tulisan gagal
  /// di mana pun → dipulihkan dari `claimUndo` ([ClaimWrite.failed]). Tidak menulis apa pun kalau slot aktif berjalan
  /// ([ClaimWrite.running]) atau `claimUndo` klaim sebelumnya masih ada (belum diputuskan, tidak boleh tertimpa).
  Future<ClaimWrite> writeClaim({required ActiveTournament claimed, required LiveSession live}) async {
    if (_promoted != null) return ClaimWrite.failed;
    await reopen();
    final box = _box;
    if (box == null) return ClaimWrite.failed;
    return writeClaimTo(TournamentStore(box), claimed: claimed, live: live);
  }

  /// Urutan tulis langkah 4.1–4.4 di [hive] (satu-satunya salinan): klaim serah di atas dan link `#/host/…` di browser
  /// luar (22.8b, tanpa R17).
  static Future<ClaimWrite> writeClaimTo(
    TournamentStore hive, {
    required ActiveTournament claimed,
    required LiveSession live,
  }) async {
    if (hive.hasClaimUndo) return ClaimWrite.failed;
    if (_running(hive)) return ClaimWrite.running;
    final own = hive.loadActive();
    try {
      await hive.saveClaimUndo(hive.snapshotForClaim());
      if (own != null) await hive.saveLastFinished(own);
      await hive.saveLive(live);
      await hive.saveActive(claimed);
      return ClaimWrite.written;
    } catch (_) {
      await _undo(hive);
      return ClaimWrite.failed;
    }
  }

  /// R17 ditolak / `412`: pulihkan dari `claimUndo` di Hive (bukan salinan memori, jebakan 22.13 #30).
  Future<void> undoClaim() async {
    final box = _box;
    if (box == null || _promoted != null) return;
    await _undo(TournamentStore(box));
  }

  /// `claimUndo` tidak ada = langkah 4.1 tidak tertulis, belum ada yang berubah. Pemulihan yang gagal (box mati)
  /// ditelan: `claimUndo` tetap ada dan boot menyelesaikannya.
  static Future<void> _undo(TournamentStore hive) async {
    final undo = hive.loadClaimUndo();
    if (undo == null) return;
    try {
      await hive.restoreClaimUndo(undo);
    } catch (_) {}
  }

  /// R17 `200`: `live` tanpa `claim`, lalu `claimUndo` dihapus (klaim sah; turnamen terakhir lama baru tergantikan
  /// sekarang, dba (b)). Tidak ditelan: gagal di sini diselesaikan boot (tabel langkah 6).
  Future<void> confirmClaim(LiveSession live) async {
    final box = _box;
    if (box == null) throw StateError('box tertutup');
    await confirmClaimTo(TournamentStore(box), live);
  }

  /// `live` tanpa `claim`, lalu `claimUndo` dihapus (juga link `#/host/…`, 22.8b).
  static Future<void> confirmClaimTo(TournamentStore hive, LiveSession live) async {
    await hive.saveLive(live);
    await hive.clearClaimUndo();
  }

  /// Hasil R17 tidak diketahui (jaringan/timeout): GET memutuskan, aturan sama dengan boot ([ClaimRecovery]).
  Future<ClaimBoot> resolveClaim(ClaimFetch fetch) async {
    final box = _box;
    if (box == null) return ClaimBoot.pending;
    return ClaimRecovery.finish(TournamentStore(box), fetch);
  }

  /// Langkah 5 setelah `200`: semua tulisan berikutnya ke Hive, bentuk sama dengan HP host biasa.
  void promote() {
    final box = _box;
    if (box != null) _promoted = TournamentStore(box);
  }

  // ---- sebelum promosi: baca kosong, tulisan dibuang (22.6) -----------------------------------------------------------

  @override
  LastSettings? loadLastSettings(SportType sport) => _promoted?.loadLastSettings(sport);

  @override
  ActiveTournament? loadActive() => _promoted?.loadActive();

  @override
  ActiveTournament? loadLastFinished() => _promoted?.loadLastFinished();

  @override
  LiveSession? loadLive() => _promoted?.loadLive();

  @override
  List<({String code, String token})> loadLiveTrash() => _promoted?.loadLiveTrash() ?? const [];

  @override
  ClaimUndo? loadClaimUndo() => _promoted?.loadClaimUndo();

  @override
  bool get hasClaimUndo => _promoted?.hasClaimUndo ?? false;

  @override
  ClaimUndo snapshotForClaim() => _promoted?.snapshotForClaim() ?? const ClaimUndo();

  @override
  Future<void> saveLastSettings(SportType sport, LastSettings settings) async =>
      _promoted?.saveLastSettings(sport, settings);

  @override
  Future<void> saveActive(ActiveTournament active) async => _promoted?.saveActive(active);

  @override
  Future<void> saveLive(LiveSession? session) async => _promoted?.saveLive(session);

  @override
  Future<void> saveLiveTrash(List<({String code, String token})> entries) async => _promoted?.saveLiveTrash(entries);

  @override
  Future<void> saveClaimUndo(ClaimUndo undo) async => _promoted?.saveClaimUndo(undo);

  @override
  Future<void> clearClaimUndo() async => _promoted?.clearClaimUndo();

  @override
  Future<void> restoreClaimUndo(ClaimUndo undo) async => _promoted?.restoreClaimUndo(undo);

  @override
  Future<void> clearActive() async => _promoted?.clearActive();

  @override
  Future<void> saveLastFinished(ActiveTournament? last) async => _promoted?.saveLastFinished(last);

  @override
  Future<void> archiveActive(ActiveTournament active) async => _promoted?.archiveActive(active);
}

/// Hasil [CoHostStore.writeClaim].
enum ClaimWrite {
  /// Langkah 4.1–4.4 tertulis; berikutnya R17.
  written,

  /// Slot aktif berisi turnamen berjalan (tab lain memulainya): R18 `active`, Hive tidak tersentuh.
  running,

  /// Tidak bisa menulis (box tidak terbuka, klaim lama belum diputuskan, tulisan gagal → sudah dipulihkan): R18
  /// `invalid`.
  failed,
}

/// Hasil penyelesaian klaim terputus (22.8a langkah 6).
enum ClaimBoot {
  /// Tidak ada klaim terputus.
  none,

  /// Dipulihkan dari `claimUndo` (atau sesi `claim` tanpa `claimUndo` dibuang): HP ini tetap seperti sebelum klaim.
  restored,

  /// Klaim sah: `live` tanpa `claim`, `claimUndo` dihapus, HP ini host turnamen itu.
  finished,

  /// GET diperlukan tapi gagal (tanpa internet): Hive dibiarkan, turnamen hasil klaim tidak dipakai (A-4).
  pending,
}

/// GET amplop untuk [ClaimRecovery] (`LiveRelay.fetchShared` ketat dengan batas waktu).
typedef ClaimFetch = Future<({LiveEnvelope? envelope, bool gone})> Function(String code);

/// Tabel 22.8a langkah 6 (`docs/data.md` → Urutan tulis saat klaim serah). Pemulihan selalu dari `claimUndo`, tidak
/// pernah menghapus `active` berdasarkan id.
abstract final class ClaimRecovery {
  /// Tulisan Hive yang gagal (kuota, mode privat) tidak melempar (security #1, boot sebelum `runApp`): hasilnya
  /// [ClaimBoot.pending], `claimUndo` tetap ada karena selalu dihapus paling akhir.
  static Future<ClaimBoot> finish(TournamentStore store, ClaimFetch fetch) async {
    try {
      return await _finish(store, fetch);
    } catch (_) {
      return ClaimBoot.pending;
    }
  }

  static Future<ClaimBoot> _finish(TournamentStore store, ClaimFetch fetch) async {
    final live = store.loadLive();
    if (!store.hasClaimUndo) {
      if (live == null || !live.claim) return ClaimBoot.none;
      // `claim` tanpa `claimUndo` (hanya simpanan rusak): sesi dibuang, turnamen lain tidak disentuh.
      await store.saveLive(null);
      return ClaimBoot.restored;
    }
    final undo = store.loadClaimUndo();
    if (undo == null) {
      // Kunci tak terbaca = "`claim` tanpa `claimUndo`" (22.6), kuncinya dihapus.
      await store.clearClaimUndo();
      if (live != null && live.claim) await store.saveLive(null);
      return ClaimBoot.restored;
    }
    if (live == null || !live.claim) {
      // Putus setelah 4.1/4.2: `live` dan `active` mentah masih sama dengan salinan → pulihkan. Selain itu `claimUndo`
      // basi (R17 `200` sudah tertulis, atau simpanan berubah sesudahnya): hanya kuncinya dihapus, isi tidak ditimpa
      // (security #2).
      final now = store.snapshotForClaim();
      if (now.live == undo.live && now.active == undo.active) {
        await store.restoreClaimUndo(undo);
        return ClaimBoot.restored;
      }
      await store.clearClaimUndo();
      return live != null && live.token != LiveSession.fromJson(undo.live)?.token
          ? ClaimBoot.finished
          : ClaimBoot.restored;
    }
    // Putus setelah 4.3/4.4 atau R17 terkirim: relay yang memutuskan.
    final ({LiveEnvelope? envelope, bool gone}) r;
    try {
      r = await fetch(live.code);
    } catch (_) {
      return ClaimBoot.pending;
    }
    final env = r.envelope;
    if (!r.gone && env == null) return ClaimBoot.pending;
    final mine = env != null && env.gen == live.gen && env.hostKey == sha256Hex(live.token).substring(0, 8);
    if (!mine) {
      // `hostKey` lain selama serah masih tertunda belum final: R17 yang lambat masih bisa diterima relay sampai
      // `until` (keputusan review CH-13, jebakan 22.13 #35). Pulihkan hanya kalau 404, `gen` beda, atau `handover`
      // sudah tidak ada.
      if (env != null && env.gen == live.gen && env.handover != null) return ClaimBoot.pending;
      await store.restoreClaimUndo(undo);
      return ClaimBoot.restored;
    }
    if (store.loadActive()?.tournament.id != live.tournamentId) {
      // Putus setelah 4.3: `active` dari amplop. Cukup decode + id: relay sudah menegakkan versi, dan HP ini sudah host
      // (payload yang tidak terbaca = dibiarkan tertunda, bukan dipulihkan → nol host).
      final decoded = TournamentCodec.decode(env.payload);
      if (decoded == null || !TournamentCodec.canEncode(decoded) || decoded.tournament.id != live.tournamentId) {
        return ClaimBoot.pending;
      }
      await store.saveActive(decoded);
    }
    await store.saveLive(live.copyWith(claim: false));
    await store.clearClaimUndo();
    return ClaimBoot.finished;
  }
}

/// U-CH25: link co-host yang dibuka di browser host live itu (host baru setelah serah) → boot sebagai host, bukan
/// co-host. Syarat: `live.code` = kode link, bukan sesi `claim`, dan turnamennya ada di slot aktif atau terakhir.
bool hostsLive(TournamentStore store, String code) {
  final live = store.loadLive();
  if (live == null || live.code != code || live.claim) return false;
  return store.loadActive()?.tournament.id == live.tournamentId ||
      store.loadLastFinished()?.tournament.id == live.tournamentId;
}
