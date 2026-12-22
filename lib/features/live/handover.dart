import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_version.dart';
import '../../models/models.dart';
import '../../services/live/co_host.dart';
import '../../services/live/live_relay.dart';
import '../../services/live/sha256.dart';
import '../../services/storage/co_host_store.dart';
import '../../services/storage/tournament_store.dart';
import '../schedule/tournament_controller.dart';
import 'browser_page.dart';
import 'co_host_mode.dart';
import 'live_host_controller.dart';
import 'persist_storage.dart';
import 'shared_sync.dart';

/// Hasil serah di HP host lama (22.8a langkah 1–4). Selain [handedOver]: tidak ada yang berubah, dialog tetap terbuka
/// (AC-CH28).
enum HandoverResult {
  /// `hostKey` relay berganti: pelepasan sudah terjadi (toast "Diserahkan ke Co-host n" lewat
  /// [handedOverNoticeProvider]); `_start` lanjut ke layar Pemain.
  handedOver,

  /// R16 `409 active` atau `declined {active}`: "Co-host n punya turnamen aktif · belum diserahkan".
  active,

  /// `declined {invalid}`: "Co-host n tidak bisa menerima · belum diserahkan" (keputusan 177).
  invalid,

  /// 20 detik + GET terakhir tanpa klaim: "Co-host n tidak terhubung · belum diserahkan".
  notConnected,

  /// R16 atau GET terakhir gagal: "Tidak ada internet · belum diserahkan".
  offline,

  /// R16 `409` lain (amplop dialog basi): baris dialog diperbarui, "Data diperbarui · ulangi" (A-5).
  stale,

  /// Live hilang (404, `gen` lain) atau token host ditolak tanpa serah: HP ini kembali mode sendiri.
  gone,

  /// Serah lain masih berjalan (ketuk ganda): tidak ada yang dilakukan.
  busy,
}

/// Toast "Diserahkan ke Co-host n" (22.8a pelepasan langkah 3). Objek baru tiap pelepasan supaya listener selalu
/// terpicu; [slot] = `handed` amplop (null kalau relay tidak menyebutnya).
class HandedOverNotice {
  final int? slot;
  const HandedOverNotice(this.slot);
}

final handedOverNoticeProvider = StateProvider<HandedOverNotice?>((ref) => null);

/// Hasil klaim serah di HP co-host yang ditunjuk (22.8a langkah 0–5).
enum ClaimResult {
  /// R17 `200` (atau GET sesudah hasil tidak diketahui membuktikannya): HP ini host, toast "Sekarang host turnamen
  /// ini" lewat [claimedNoticeProvider].
  claimed,

  /// R18 `active`: slot aktif HP ini berisi turnamen berjalan; Hive tidak tersentuh.
  active,

  /// R18 `invalid`: payload/`gen` tidak lolos, atau tulisan Hive gagal (sudah dipulihkan).
  invalid,

  /// R18 `invalid` tanpa tulisan: simpanan browser ini tidak terbuka (mode privat/kuota, `canPromote` false). Turnamen
  /// tetap di host lama ("tidak bisa menerima · belum diserahkan").
  noStorage,

  /// R17 ditolak (400/410/403/401, atau `412` saat serah tidak lagi menunjuk slot ini): dipulihkan, tetap co-host.
  refused,

  /// Hasil R17 tidak diketahui (jaringan/timeout): Hive dibiarkan, GET berikutnya memutuskan.
  pending,

  /// Tidak dijalankan: bukan co-host bersesi, sudah dipromosikan, atau klaim lain sedang berjalan.
  ignored,
}

/// Naik tiap HP co-host jadi host lewat klaim (toast "Sekarang host turnamen ini", CH-9/CH-16).
final claimedNoticeProvider = StateProvider<int>((ref) => 0);

/// `navigator.storage.persist()` setelah klaim berhasil; di-override test.
final persistStorageProvider = Provider<void Function()>((ref) => persistStorage);

/// Token host baru `H` (22.8a langkah 3): 32 byte `Random.secure()` → 64 hex, bentuk sama dengan token relay R1.
String newHostToken() {
  final rnd = Random.secure();
  return [for (var i = 0; i < 32; i++) rnd.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

/// Boot (22.8a langkah 6, `main()` sebelum layar pertama dan sebelum `LiveHostController` memuat `live`): klaim serah
/// terputus diselesaikan atau dipulihkan lewat `claimUndo`. [store] = yang dipakai app. Klaim tertunda (GET gagal atau
/// serah masih berjalan): Hive dibiarkan, app membaca salinan memori pra-klaim dan [pending] = Hive asli untuk
/// [pendingClaimStoreProvider] (baca saja sampai GET memutuskan, `docs/data.md` → Klaim tertunda).
Future<({TournamentStore store, TournamentStore? pending})> finishInterruptedClaim(
  TournamentStore store,
  LiveRelay relay, {
  void Function() persist = persistStorage,
}) async {
  final result = await ClaimRecovery.finish(store, _boundedFetch(relay));
  switch (result) {
    case ClaimBoot.finished:
      persist();
      return (store: store, pending: null);
    case ClaimBoot.pending:
      final view = TournamentStore.memory();
      final undo = store.loadClaimUndo();
      if (undo != null) await view.restoreClaimUndo(undo);
      // Pengaturan terakhir ikut, supaya Konfigurasi yang dibuka tetap terisi.
      for (final sport in SportType.values) {
        final settings = store.loadLastSettings(sport);
        if (settings != null) await view.saveLastSettings(sport, settings);
      }
      return (store: view, pending: store);
    case ClaimBoot.none || ClaimBoot.restored:
      return (store: store, pending: null);
  }
}

/// Hasil boot link `#/host/KODE-H` di browser luar (22.8b). Selain [offline]: `main()` pindah ke alamat tanpa fragment.
enum HostLinkBoot {
  /// `hostKey` terbukti: turnamen + sesi host tertulis (urutan 22.8a langkah 4 tanpa R17), HP ini host.
  moved,

  /// `hostKey` beda, 404, `gen` beda, payload tidak sah, atau simpanan tidak bisa ditulis: tidak ada yang ditulis.
  refused,

  /// Slot aktif berisi turnamen berjalan (pola R18 `active`): tidak ada yang ditulis.
  running,

  /// Slot aktif berjalan dan `live` lokal sudah berkode sama dengan link ("Buka di browser" diketuk dua kali, 24bd):
  /// tidak ada yang ditulis, tanpa toast 24bf.
  same,

  /// GET gagal: "Tidak ada internet", link tetap di address bar sampai dicoba ulang.
  offline,
}

/// Boot link `#/host/KODE-H` (22.8b): satu GET → `hostKey` = 8 hex SHA-256(H) dan `gen` dicatat → urutan tulis 22.8a
/// langkah 4 (dengan `claimUndo`, tanpa R17: kepemilikan sudah terbukti `hostKey`) → `live` tanpa `claim`. [hive] =
/// simpanan Hive browser ini setelah [finishInterruptedClaim]; null = tidak bisa ditulis (box gagal dibuka, klaim lama
/// tertunda). WebView asal tidak melepas apa pun: kedua wadah memegang token yang sama (jebakan 22.13 #34).
Future<HostLinkBoot> takeHostLink(
  TournamentStore? hive,
  LiveRelay relay,
  ({String code, String token}) link, {
  String version = appVersion,
}) async {
  if (hive == null || hive.hasClaimUndo) return HostLinkBoot.refused;
  // Cek slot dulu, tanpa internet: link tidak sah/offline pun berhenti di sini (keputusan 183).
  if (CoHostStore.ownHasRunningIn(hive)) {
    return hive.loadLive()?.code == link.code ? HostLinkBoot.same : HostLinkBoot.running;
  }
  final LiveEnvelope? env;
  try {
    final r = await _boundedFetch(relay)(link.code);
    if (r.gone) return HostLinkBoot.refused;
    env = r.envelope;
  } catch (_) {
    return HostLinkBoot.offline;
  }
  // `since` 0 selalu menjawab amplop; 204 di sini = jawaban janggal, dicoba ulang seperti tanpa internet.
  if (env == null) return HostLinkBoot.offline;
  if (env.gen == null || env.hostKey != sha256Hex(link.token).substring(0, 8)) return HostLinkBoot.refused;
  // Sesi live lama browser ini untuk kode yang sama dengan `gen` lain = live itu sudah diganti (I-CH9).
  final local = hive.loadLive();
  if (local != null && local.code == link.code && local.gen != null && local.gen != env.gen) {
    return HostLinkBoot.refused;
  }
  final verdict = RemoteCheck.verdict(null, env.payload, version);
  if (verdict is! RemoteOk) return HostLinkBoot.refused;
  final live = LiveSession(
    tournamentId: verdict.decoded.tournament.id,
    code: link.code,
    token: link.token,
    sentAt: DateTime.fromMillisecondsSinceEpoch(env.at),
    coHosts: [for (final c in env.cohosts) CoHostRef(slot: c.slot, id: c.id, dead: c.dead)],
    claim: true,
    gen: env.gen,
  );
  switch (await CoHostStore.writeClaimTo(hive, claimed: verdict.decoded, live: live)) {
    case ClaimWrite.running:
      return HostLinkBoot.running;
    case ClaimWrite.failed:
      return HostLinkBoot.refused;
    case ClaimWrite.written:
      break;
  }
  try {
    await CoHostStore.confirmClaimTo(hive, live.copyWith(claim: false));
  } catch (_) {
    // `claim` + `claimUndo` tertinggal: boot berikutnya (22.8a langkah 6) melihat `hostKey` = kunci H → selesai.
  }
  return HostLinkBoot.moved;
}

/// GET amplop klaim dengan batas tunggu `lastFetchTimeout` (boot dan klaim tertunda).
ClaimFetch _boundedFetch(LiveRelay relay) =>
    (code) => relay.fetchShared(code, since: 0, meta: 0).timeout(HandoverController.lastFetchTimeout);

/// Boot ulang web (`location.reload()`); di-override test.
final reloadPageProvider = Provider<void Function()>((ref) => reloadPage);

/// Event `online` browser; hasilnya membatalkan. Di-override test.
final onlineListenerProvider = Provider<void Function() Function(void Function())>((ref) => listenOnline);

/// Klaim tertunda selama sesi (`docs/data.md` → Klaim tertunda langkah 3): `ClaimRecovery.finish` di Hive asli tiap 10
/// detik dan saat browser `online`. Hasil selain tertunda → boot ulang, yang memuat Hive yang sudah diputuskan. Salinan
/// memori tidak berubah selama itu (gerbang `TournamentController`), jadi tidak ada keadaan campuran.
class ClaimPendingWatcher extends Notifier<void> {
  Timer? _timer;
  void Function()? _unlisten;
  bool _checking = false;
  bool _done = false;

  @override
  void build() {
    ref.onDispose(() {
      _timer?.cancel();
      _unlisten?.call();
    });
    if (ref.read(pendingClaimStoreProvider) == null) return;
    _timer = Timer.periodic(SharedSyncController.interval, (_) => unawaited(check()));
    _unlisten = ref.read(onlineListenerProvider)(() => unawaited(check()));
  }

  Future<void> check() async {
    final hive = ref.read(pendingClaimStoreProvider);
    if (hive == null || _checking || _done) return;
    _checking = true;
    try {
      final result = await ClaimRecovery.finish(hive, _boundedFetch(ref.read(liveRelayProvider)));
      if (result == ClaimBoot.pending) return;
      _done = true;
      _timer?.cancel();
      if (result == ClaimBoot.finished) ref.read(persistStorageProvider)();
      ref.read(reloadPageProvider)();
    } finally {
      _checking = false;
    }
  }
}

final claimPendingWatcherProvider = NotifierProvider<ClaimPendingWatcher, void>(ClaimPendingWatcher.new);

/// Serah host: sisi HP host lama ([handOver], pelepasan) dan sisi HP co-host yang ditunjuk ([claim]) (22.8a). State =
/// slot yang sedang diserahkan ("Menyerahkan…" tanpa Batal), null = tidak ada.
class HandoverController extends Notifier<int?> {
  /// Interval ambil selama "Menyerahkan…" dan batas klaim (jam lokal sejak `202`, bukan jam relay, jebakan 22.13 #22).
  static const pollInterval = Duration(seconds: 3);
  static const window = Duration(seconds: 20);
  static const lastFetchTimeout = Duration(seconds: 5);

  /// Batas ulang klaim setelah `412` (relay juga menutupnya lewat `until` 20 detik).
  static const maxClaimAttempts = 5;

  bool _disposed = false;
  bool _claiming = false;
  Timer? _resolveTimer;

  /// Naik tiap pelepasan: serah yang sedang menunggu tahu sync sudah melepas lebih dulu.
  int _releases = 0;

  LiveRelay get _relay => ref.read(liveRelayProvider);

  /// Sesi `claim: true` bukan milik HP host lama (22.6).
  LiveSession? get _session {
    if (_disposed) return null;
    final s = ref.read(liveSessionProvider);
    return s == null || s.claim ? null : s;
  }

  @override
  int? build() {
    ref.onDispose(() {
      _disposed = true;
      _resolveTimer?.cancel();
    });
    return null;
  }

  /// Baris dialog "Mulai turnamen baru?" (22.8a) dari amplop terakhir sync, tanpa permintaan tambahan. Null = tanpa
  /// co-host (dialog 3.10). Kosong = dialog lama + "Co-host ikut dicabut." (19Q, AC-CH29): relay tidak terjangkau
  /// (offline atau belum pernah berhasil mengambil sejak app dibuka) atau nol baris bisa dipilih. Selain itu baris
  /// [HandoverRules.rows] (yang mati ikut tampil).
  List<HandoverRow>? rows() {
    final s = _session;
    if (s == null || s.coHosts.isEmpty) return null;
    final view = ref.read(sharedSyncViewProvider);
    final env = ref.read(sharedSyncProvider.notifier).lastEnvelope;
    if (view == null || view.offline || view.lastOk == null || env == null) return const [];
    final rows = HandoverRules.rows(env.cohosts, ref.read(appVersionProvider));
    return rows.any((r) => r.enabled) ? rows : const [];
  }

  /// R16, lalu ambil tiap 3 detik sampai `hostKey` berganti (berhasil → pelepasan), `declined` untuk [slot], atau 20
  /// detik lewat → satu GET terakhir (batas 5 detik). Relay menolak klaim setelah `until` dan klaim atomik, jadi GET
  /// sesudah 20 detik melihat hasil akhir.
  Future<HandoverResult> handOver(int slot) async {
    if (state != null) return HandoverResult.busy;
    final s = _session;
    if (s == null) return HandoverResult.gone;
    state = slot;
    // Pelepasan oleh sync yang menyalip serah ini tetap = berhasil (keputusan review CH-6).
    final releases = _releases;
    try {
      final LiveResult<int> r;
      try {
        r = await _relay.handOver(s.code, s.token, slot);
      } on LiveRelayException {
        return HandoverResult.offline;
      } catch (_) {
        return HandoverResult.offline;
      }
      switch (r) {
        case LiveOk():
          break;
        case LiveRefused(reason: LiveRefusal.active):
          return HandoverResult.active;
        case LiveRefused(reason: LiveRefusal.gone):
          _dropSession(s);
          return HandoverResult.gone;
        case LiveRefused(reason: LiveRefusal.forbidden):
          return await releaseIfHandedOver() || _releases != releases ? HandoverResult.handedOver : HandoverResult.gone;
        case LiveRefused() || LiveConflict():
          await _refreshRows(s);
          return HandoverResult.stale;
      }
      return await _await(s, slot, releases);
    } finally {
      if (!_disposed) state = null;
    }
  }

  /// Batas 20 detik = timer sejak `202` (termasuk lama tiap ambil, keputusan review CH-6), lalu satu GET terakhir.
  Future<HandoverResult> _await(LiveSession s, int slot, int releases) async {
    var expired = false;
    final deadline = Completer<void>();
    final windowTimer = Timer(window, () {
      expired = true;
      if (!deadline.isCompleted) deadline.complete();
    });
    try {
      while (true) {
        if (!expired) await _sleep(pollInterval, deadline.future);
        final last = expired;
        if (_disposed) return HandoverResult.gone;
        // Sync bisa sudah melepas (ambil berkala melihat `hostKey` lain) atau live hilang.
        if (_releases != releases) return HandoverResult.handedOver;
        if (_session?.code != s.code) return HandoverResult.gone;
        LiveEnvelope? env;
        var failed = false;
        try {
          final f = await _relay.fetchShared(s.code, since: 0, meta: 0).timeout(last ? lastFetchTimeout : pollInterval);
          if (_releases != releases) return HandoverResult.handedOver;
          if (f.gone) {
            _dropSession(s);
            return HandoverResult.gone;
          }
          env = f.envelope;
        } catch (_) {
          failed = true;
        }
        if (_disposed) return HandoverResult.gone;
        if (_releases != releases) return HandoverResult.handedOver;
        if (env != null) {
          if (s.gen != null && env.gen != s.gen) {
            // `gen` lain = live hilang (I-CH9), bukan serah.
            _dropSession(s);
            return HandoverResult.gone;
          }
          if (env.hostKey != _hostKeyOf(s.token)) {
            return await releaseFromEnvelope(env) || _releases != releases
                ? HandoverResult.handedOver
                : HandoverResult.gone;
          }
          final declined = env.declined;
          if (declined != null && declined.slot == slot) {
            return declined.reason == 'active' ? HandoverResult.active : HandoverResult.invalid;
          }
        }
        if (last) return failed ? HandoverResult.offline : HandoverResult.notConnected;
      }
    } finally {
      windowTimer.cancel();
    }
  }

  /// Jeda [d], atau kurang kalau [until] selesai lebih dulu; timernya dibatalkan (tidak ada timer tersisa).
  static Future<void> _sleep(Duration d, Future<void> until) {
    final done = Completer<void>();
    final timer = Timer(d, () {
      if (!done.isCompleted) done.complete();
    });
    until.then((_) {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  /// R16 `409` selain `active`: amplop terbaru lewat sync supaya baris dialog ([rows]) ikut diperbarui.
  Future<void> _refreshRows(LiveSession s) async {
    try {
      final f = await _relay.fetchShared(s.code, since: 0, meta: 0).timeout(SharedSyncController.timeout);
      if (f.envelope case final env?) await ref.read(sharedSyncProvider.notifier).adoptEnvelope(env);
    } catch (_) {}
  }

  /// Pelepasan dari amplop (kait sync `onHostKeyChanged`, langkah 3 serah): hanya kalau sesi ber-`gen`, `gen` amplop
  /// sama, dan `hostKey` bukan kunci token sendiri (I-CH9, pertahanan berlapis). Idempoten: sesi sudah null = selesai.
  /// True = dilepas sekarang.
  Future<bool> releaseFromEnvelope(LiveEnvelope env) async {
    final s = _session;
    if (s == null || s.gen == null || env.gen != s.gen || env.hostKey == _hostKeyOf(s.token)) return false;
    await releaseHandedOver(env.handed);
    return true;
  }

  /// 403 pada permintaan bertoken host (R5, R9–R12, R16): satu GET menentukan apakah live sudah diserahkan (jebakan
  /// 22.13 #21). True = sudah dilepas; false = bukan serah (pemanggil memakai pola 3.10).
  Future<bool> releaseIfHandedOver() async {
    final s = _session;
    // Sesi tanpa `gen` (live 3.10) tidak pernah dilepas (I-CH9): tanpa GET, pola 3.10 byte-sama.
    if (s == null || s.gen == null) return false;
    try {
      final f = await _relay.fetchShared(s.code, since: 0, meta: 0).timeout(SharedSyncController.timeout);
      final env = f.envelope;
      return env != null && await releaseFromEnvelope(env);
    } catch (_) {
      return false;
    }
  }

  /// Pelepasan setelah serah (22.8a), urutan wajib: (1) sesi live null **tanpa** R12 dan tanpa `liveTrash` (live milik
  /// host baru); (2) turnamen itu dihapus dari slot aktif/terakhir; (3) toast. (1) sebelum (2) supaya
  /// `LiveHostController._onTournament` tidak menganggapnya "dibuang" dan menghapus live (jebakan 22.13 #19).
  Future<void> releaseHandedOver(int? handedSlot) async {
    final s = _session;
    if (s == null) return;
    ref.read(liveSessionProvider.notifier).set(null);
    _releases++;
    await ref.read(tournamentProvider.notifier).release(s.tournamentId);
    if (_disposed) return;
    ref.read(handedOverNoticeProvider.notifier).state = HandedOverNotice(handedSlot ?? state);
  }

  /// Live hilang: sesi null seperti 3.10 (turnamen lokal tidak disentuh, bukan pelepasan).
  void _dropSession(LiveSession s) {
    if (_session?.code == s.code) ref.read(liveSessionProvider.notifier).set(null);
  }

  // ---- sisi HP co-host yang ditunjuk (22.8a langkah 0–5) ---------------------------------------------------------

  /// Klaim serah, dipicu sync co-host saat amplop menunjuk [slot] sendiri. Tulisan Hive hanya lewat
  /// [CoHostStore.writeClaim] dan sesudahnya; simpan dulu, baru R17 (I-CH6).
  Future<ClaimResult> claim(LiveEnvelope env, int slot) async {
    if (_disposed || _claiming) return ClaimResult.ignored;
    final sync = ref.read(sharedSyncProvider.notifier);
    final cred = sync.coHostCredential;
    final store = ref.read(tournamentStoreProvider);
    if (cred == null || cred.session.isEmpty || store is! CoHostStore || store.promoted) return ClaimResult.ignored;
    _claiming = true;
    try {
      return await _claim(env, slot, cred, store, sync);
    } finally {
      _claiming = false;
    }
  }

  Future<ClaimResult> _claim(
    LiveEnvelope env,
    int slot,
    CoHostCredential cred,
    CoHostStore store,
    SharedSyncController sync,
  ) async {
    // Langkah 0: fallback memori tidak pernah gagal menulis, jadi host baru akan kehilangan turnamen saat tab ditutup.
    if (!store.canPromote) return _decline(cred, ClaimResult.noStorage);
    var current = env;
    for (var attempt = 0; attempt < maxClaimAttempts; attempt++) {
      // Langkah 1: snapshot box tab co-host basi (jebakan 22.13 #31).
      await store.reopen();
      if (_disposed) return ClaimResult.ignored;
      if (!store.canPromote) return _decline(cred, ClaimResult.noStorage);
      if (store.ownHasRunning()) return _decline(cred, ClaimResult.active);
      // Langkah 2: 22.5.3 langkah 1–4 (langkah 1 sudah di `LiveEnvelope.decode`) + turnamen yang dilihat tab + `gen`.
      final viewed = ref.read(tournamentProvider)?.tournament.id;
      final verdict = viewed == null
          ? null
          : RemoteCheck.verdict(null, current.payload, ref.read(appVersionProvider), tournamentId: viewed);
      // `gen` wajib ada: dua `gen` null tidak membuktikan DO yang sama (security #5).
      if (verdict is! RemoteOk || current.gen == null || current.gen != sync.coHostGen) {
        return _decline(cred, ClaimResult.invalid);
      }
      // Langkah 3.
      final token = newHostToken();
      final live = LiveSession(
        tournamentId: verdict.decoded.tournament.id,
        code: cred.code,
        token: token,
        sentAt: DateTime.fromMillisecondsSinceEpoch(current.at),
        coHosts: [
          for (final c in current.cohosts)
            if (c.slot != slot) CoHostRef(slot: c.slot, id: c.id, dead: c.dead),
        ],
        claim: true,
        // Keputusan 182: penanda hasil serah ikut sejak sesi klaim; pemulihan cukup membuang `claim`.
        promoted: true,
        gen: current.gen,
      );
      // Langkah 4.
      switch (await store.writeClaim(claimed: verdict.decoded, live: live)) {
        case ClaimWrite.running:
          return _decline(cred, ClaimResult.active);
        case ClaimWrite.failed:
          return _decline(cred, ClaimResult.invalid);
        case ClaimWrite.written:
          break;
      }
      // Container dibuang di tengah: R17 tidak terkirim, boot memulihkan (GET: `hostKey` bukan milik `H`).
      if (_disposed) return ClaimResult.pending;
      // Langkah 5.
      final LiveResult<({int rev, int meta, String hostKey})> r;
      try {
        r = await _relay
            .claim(cred.code, cred.bearer, ifMatch: current.rev, tokenHash: sha256Hex(token))
            .timeout(SharedSyncController.timeout);
      } catch (_) {
        // Relay mungkin sudah menerima: bukan klaim ulang, GET yang memutuskan (jebakan 22.13 #10).
        _resolveLater(store, live.copyWith(claim: false));
        return ClaimResult.pending;
      }
      if (_disposed) return ClaimResult.pending;
      switch (r) {
        case LiveOk():
          final confirmed = live.copyWith(claim: false);
          try {
            await store.confirmClaim(confirmed);
          } catch (_) {
            // Klaim sudah sah di relay; Hive yang tertinggal (`claim` + `claimUndo`) diselesaikan boot.
          }
          await _promote(store, confirmed);
          return ClaimResult.claimed;
        case LiveConflict(:final latest):
          await store.undoClaim();
          // Host lama menyimpan versi lebih baru: ulangi dengan payload terbaru selama serah masih menunjuk slot ini.
          if (latest.handover != slot) return ClaimResult.refused;
          current = latest;
        case LiveRefused():
          // 400/410/403/401: tetap co-host; status `revoked`/`dead`/`needPin` dari ambil/aksi berikutnya.
          await store.undoClaim();
          return ClaimResult.refused;
      }
    }
    return ClaimResult.refused;
  }

  /// R18 dengan alasan [result] (`active` atau `invalid`); gagal kirim ditelan (host lama: "tidak terhubung").
  Future<ClaimResult> _decline(CoHostCredential cred, ClaimResult result) async {
    final reason = result == ClaimResult.active ? 'active' : 'invalid';
    try {
      await _relay.decline(cred.code, cred.bearer, reason: reason).timeout(SharedSyncController.timeout);
    } catch (_) {}
    return result;
  }

  /// Hasil R17 tidak diketahui: GET sekarang, lalu tiap siklus ambil sampai diputuskan ([ClaimRecovery]).
  void _resolveLater(CoHostStore store, LiveSession confirmed) {
    _resolveTimer?.cancel();
    Future<void> attempt() async {
      if (_disposed) return;
      // `resolveClaim` tidak melempar: tulisan Hive yang gagal = tertunda, dicoba lagi (security #1).
      final result = await store.resolveClaim(
        (code) => _relay.fetchShared(code, since: 0, meta: 0).timeout(SharedSyncController.timeout),
      );
      if (_disposed) return;
      switch (result) {
        case ClaimBoot.finished:
          await _promote(store, confirmed);
        case ClaimBoot.pending:
          _resolveTimer = Timer(SharedSyncController.interval, () => unawaited(attempt()));
        case ClaimBoot.restored || ClaimBoot.none:
          break;
      }
    }

    unawaited(attempt());
  }

  /// Promosi di tempat (jebakan 22.13 #23): tanpa muat ulang dan tanpa invalidate `tournamentProvider`, supaya Input
  /// Skor/sheet yang terbuka tetap terbuka dan menyimpan sebagai host (19.3a langkah 20). `liveHostProvider` juga tidak
  /// di-invalidate: Riverpod memakai ulang Notifier yang `onDispose`-nya sudah menandai dibuang (controller mati). Ia
  /// sudah mendengar `liveSessionProvider`, jadi sesi host dari [SharedSyncController.becomeHost] langsung terpakai.
  Future<void> _promote(CoHostStore store, LiveSession session) async {
    store.promote();
    // Konfirmasi diulang lewat store yang sudah dipromosikan: `confirmClaim` yang gagal tidak meninggalkan `claimUndo`
    // basi (security #2). Gagal lagi = boot yang menyelesaikan.
    try {
      await store.saveLive(session);
      await store.clearClaimUndo();
    } catch (_) {}
    if (_disposed) return;
    ref.read(lastFinishedProvider.notifier).state = store.loadLastFinished();
    ref.read(sharedSyncProvider.notifier).becomeHost(session);
    ref.read(coHostPromotedProvider.notifier).state = true;
    ref.read(tabSessionProvider).clear(session.code);
    ref.read(persistStorageProvider)();
    ref.read(claimedNoticeProvider.notifier).state++;
  }

  String? _keyOf;
  String? _key;
  String _hostKeyOf(String token) {
    if (_keyOf != token) {
      _key = sha256Hex(token).substring(0, 8);
      _keyOf = token;
    }
    return _key!;
  }
}

final handoverProvider = NotifierProvider<HandoverController, int?>(HandoverController.new);
