import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/live/co_host.dart';
import '../../services/live/live_relay.dart';
import '../../services/live/sha256.dart';
import '../schedule/tournament_controller.dart';
import 'live_host_controller.dart';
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

/// Serah host, sisi HP host lama (22.8a; sisi HP yang ditunjuk = CH-13). State = slot yang sedang diserahkan
/// ("Menyerahkan…" tanpa Batal), null = tidak ada.
class HandoverController extends Notifier<int?> {
  /// Interval ambil selama "Menyerahkan…" dan batas klaim (jam lokal sejak `202`, bukan jam relay, jebakan 22.13 #22).
  static const pollInterval = Duration(seconds: 3);
  static const window = Duration(seconds: 20);
  static const lastFetchTimeout = Duration(seconds: 5);

  bool _disposed = false;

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
    ref.onDispose(() => _disposed = true);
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
    ref.read(handedOverNoticeProvider.notifier).state = HandedOverNotice(handedSlot);
  }

  /// Live hilang: sesi null seperti 3.10 (turnamen lokal tidak disentuh, bukan pelepasan).
  void _dropSession(LiveSession s) {
    if (_session?.code == s.code) ref.read(liveSessionProvider.notifier).set(null);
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
