import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals, protected;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_version.dart';
import '../../models/models.dart';
import '../../services/live/co_host.dart';
import '../../services/live/live_relay.dart';
import '../../services/live/sha256.dart';
import '../../services/storage/tournament_codec.dart';
import '../schedule/tournament_controller.dart';
import 'handover.dart';
import 'live_host_controller.dart';

/// Versi app ini untuk cek `MAJOR.MINOR` (22.5.1, 22.5.3); di-override test (19J).
final appVersionProvider = Provider<String>((ref) => appVersion);

/// Kredensial tulis co-host (22.2, 22.7a): `T` dari link + sesi tab `S` dari PIN benar. Hanya di memori.
class CoHostCredential {
  final String code;
  final String token;
  final String session;
  const CoHostCredential({required this.code, required this.token, required this.session});

  String get bearer => '$token.$session';

  /// Id publik di amplop = 4 huruf pertama `T`.
  String get id => token.substring(0, 4);
}

enum SyncRole { host, coHost }

/// Keadaan data bersama (22.5.1). Koneksi terpisah ([SharedSyncView.offline]).
enum SyncStatus {
  live,

  /// Co-host: id publik tidak ada di `cohosts` (atau relay menjawab `409 tournament`): baca saja, tetap mengambil.
  revoked,

  /// Co-host: PIN salah 5 kali, link mati: baca saja.
  dead,

  /// 404 / `gen` lain: live hilang, berhenti mengambil.
  gone,

  /// Co-host: `MAJOR.MINOR` beda dengan `hostApp` (tag 24ai); kembali [live] begitu sama lagi.
  versionMismatch,

  /// Co-host: payload relay tidak terbaca (pola penonton).
  unreadable,
}

/// Untuk tag dan toast layar (CH-9/CH-10). Null = mode sendiri.
class SharedSyncView {
  final SyncRole role;
  final SyncStatus status;

  /// Dua pengambilan berturut-turut gagal: tag "Offline · [lastOk]".
  final bool offline;
  final DateTime? lastOk;

  /// `hostApp` amplop terakhir (teks versi 24ai).
  final String? hostApp;

  const SharedSyncView({required this.role, required this.status, this.offline = false, this.lastOk, this.hostApp});
}

final sharedSyncViewProvider = StateProvider<SharedSyncView?>((ref) => null);

/// Naik 1 tiap HP host menolak data relay tidak sah (19N): toast "Co-host dicabut · perubahan tidak sah". HP host
/// sudah kembali ke mode sendiri saat itu, jadi bukan bagian [SharedSyncView].
final invalidDataNoticeProvider = StateProvider<int>((ref) => 0);

/// Hasil memproses satu amplop: [latest] = versi relay yang lolos cek (sudah diadopsi kalau lebih baru), [halt] =
/// sync berhenti / berganti mode di tengah jalan (live hilang, kunci host lain, data tidak sah).
typedef _Applied = ({ActiveTournament? latest, _Halt? halt});

enum _Halt {
  /// Live hilang / bukan host lagi: `gone`.
  gone,

  /// Data relay tidak sah (host sudah kembali ke mode sendiri): commit menjawab bentrok atas dasar yang sama, jadi
  /// ulangan pengguna tersimpan lokal (keputusan review CH-5).
  invalidData,
}

/// Ambil + kirim turnamen bersama host dan co-host (logic.md 22.5). State = mode bersama; false = mode sendiri (3.10):
/// `_commit` langsung `state = next` tanpa relay.
///
/// Host: aktif selama `LiveSession.coHosts` tidak kosong, di layar mana pun, untuk turnamen di slot aktif atau slot
/// terakhir (22.4a). Co-host: aktif sejak [startCoHost]; tidak pernah menulis lokal.
class SharedSyncController extends Notifier<bool> {
  static const interval = Duration(seconds: 10);

  /// Batas tunggu tulis dan ambil (U-CH13), bukan `LiveRelay._timeout` 15 detik (jebakan 22.13 #9).
  static const timeout = Duration(seconds: 10);

  SyncRole? _role;
  CoHostCredential? _cred;
  String? _code;

  /// `rev`/`meta` hanya di memori (22.6); null = belum diketahui sejak app dibuka (22.5.2 langkah 2).
  int? _rev;
  int? _meta;

  /// Co-host: `gen` amplop pertama di tab ini (I-CH9). [_genSeen] membedakan "belum ada amplop" dari amplop ber-`gen`
  /// null, supaya `gen` null pertama tidak menerima `gen` apa pun sesudahnya.
  String? _coGen;
  bool _genSeen = false;

  /// Turnamen yang diikuti: host = `LiveSession.tournamentId`, co-host = hasil adopsi pertama.
  String? _tournamentId;
  String? _hostApp;
  String? _ownHostKey;
  String? _ownHostKeyOf;
  int? _claimedMeta;

  SyncStatus _status = SyncStatus.live;
  int _failures = 0;
  DateTime? _lastOk;

  bool _committing = false;

  /// Host: amplop terakhir yang lolos cek `gen` + `hostKey` (baris dialog serah 22.8a, tanpa permintaan tambahan).
  LiveEnvelope? _lastEnvelope;
  LiveEnvelope? get lastEnvelope => _role == SyncRole.host ? _lastEnvelope : null;

  /// Naik tiap commit mulai dan selesai: hasil ambil yang dimulai sebelum commit selesai dibuang (I-CH2).
  int _epoch = 0;
  bool _fetching = false;
  bool _hidden = false;
  bool _disposed = false;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  LiveRelay get _relay => ref.read(liveRelayProvider);
  String get _appVersion => ref.read(appVersionProvider);
  LiveSession? get _session => _disposed ? null : ref.read(liveSessionProvider);

  @override
  bool build() {
    ref.onDispose(() {
      _disposed = true;
      _stopPolling();
    });
    // Mode sendiri: hanya mengamati sesi, tanpa permintaan apa pun (AC-CH1).
    ref.listen(liveSessionProvider, (_, next) => _onSession(next));
    final s = ref.read(liveSessionProvider);
    if (!_isShared(s)) return false;
    _followHost(s!);
    return true;
  }

  static bool _isShared(LiveSession? s) => s != null && s.coHosts.isNotEmpty;

  /// Dipakai `_commit`: mode bersama hanya untuk turnamen yang diikuti. Co-host selalu (tidak pernah menulis lokal,
  /// security #3); host: turnamen `LiveSession.tournamentId`. Belum diketahui = ikut state.
  bool covers(String tournamentId) =>
      _role == SyncRole.coHost || _tournamentId == null || _tournamentId == tournamentId;

  // ---- peran -----------------------------------------------------------------------------------------------------

  /// Mode co-host (22.7): dipanggil setelah PIN benar / sesi tab dipulihkan.
  void startCoHost(CoHostCredential cred) {
    _role = SyncRole.coHost;
    _cred = cred;
    if (_code != cred.code) _resetLive(cred.code);
    _coGen = null;
    _genSeen = false;
    _tournamentId = null;
    _status = SyncStatus.live;
    state = true;
    _startPolling();
  }

  /// Co-host → host di tempat setelah klaim serah (22.8a, jebakan 22.13 #23): `rev`/`meta` dipertahankan.
  void becomeHost(LiveSession session) {
    _role = SyncRole.host;
    _cred = null;
    _status = SyncStatus.live;
    ref
        .read(liveSessionProvider.notifier)
        .set(session.gen == null && _coGen != null ? session.copyWith(gen: _coGen) : session);
  }

  void _onSession(LiveSession? s) {
    if (_disposed || _role == SyncRole.coHost) return;
    if (!_isShared(s)) {
      if (_role == null) return;
      _role = null;
      _tournamentId = null;
      // Ambil yang sedang jalan dibuang: amplop lama tidak boleh mengembalikan daftar co-host lama (Cabut semua tanpa
      // internet, data tidak sah; keputusan review CH-6). Kiriman R5 sesudahnya mengubah `rev`, jadi dilupakan juga.
      _epoch++;
      _rev = null;
      _meta = null;
      _stopPolling();
      state = false;
      _publish();
      return;
    }
    final starting = _role == null;
    _followHost(s!);
    if (starting) state = true;
    _publish();
  }

  void _followHost(LiveSession s) {
    _role = SyncRole.host;
    if (_code != s.code) _resetLive(s.code);
    _tournamentId = s.tournamentId;
    _startPolling();
  }

  void _resetLive(String code) {
    _code = code;
    _lastEnvelope = null;
    _rev = null;
    _meta = null;
    _failures = 0;
    _claimedMeta = null;
  }

  // ---- kait untuk task berikutnya --------------------------------------------------------------------------------

  /// Host: `hostKey` amplop ≠ kunci token sendiri (dan `gen` sama) → pelepasan serah 22.8a (CH-6). Dipanggil tiap
  /// ambil/commit yang melihatnya sampai sesi null: pelepasan idempoten dan memeriksa `gen` lagi.
  @protected
  Future<void> onHostKeyChanged(LiveEnvelope envelope) =>
      ref.read(handoverProvider.notifier).releaseFromEnvelope(envelope);

  /// Co-host: `handover.slot` = slot sendiri → klaim 22.8a, sekali per nilai `meta`.
  @protected
  Future<void> onHandover(LiveEnvelope envelope, int slot) async {
    await ref.read(handoverProvider.notifier).claim(envelope, slot);
  }

  /// Co-host: kredensial tulis tab ini (R17/R18 klaim serah). Null di peran lain.
  CoHostCredential? get coHostCredential => _role == SyncRole.coHost ? _cred : null;

  /// Co-host: `gen` amplop pertama di tab ini (22.8a langkah 2).
  String? get coHostGen => _role == SyncRole.coHost ? _coGen : null;

  // ---- ambil (22.5.1) --------------------------------------------------------------------------------------------

  void _startPolling() {
    if (_lifecycle != null || _disposed) return;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    // Sekali saat mulai, sesudah build/listener selesai.
    Future.microtask(_poll);
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    // Listener baru mulai dari "terlihat"; nilai lama membuat `_schedule` diam selamanya.
    _hidden = false;
  }

  void _onLifecycle(AppLifecycleState lifecycle) {
    final hidden = lifecycle == AppLifecycleState.hidden || lifecycle == AppLifecycleState.paused;
    if (hidden == _hidden) return;
    _hidden = hidden;
    _timer?.cancel();
    // Terlihat lagi: langsung ambil.
    if (!hidden) unawaited(_poll());
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_disposed || _role == null || _lifecycle == null || _hidden) return;
    _timer = Timer(interval, _poll);
  }

  Future<void> _poll() async {
    if (_disposed || _role == null || _lifecycle == null || _fetching) return;
    _timer?.cancel();
    if (_committing) {
      _schedule();
      return;
    }
    final code = _code!;
    final epoch = _epoch;
    _fetching = true;
    try {
      final r = await _relay.fetchShared(code, since: _rev ?? 0, meta: _meta ?? 0).timeout(timeout);
      if (_disposed || _role == null || _committing || epoch != _epoch || code != _code) return;
      _failures = 0;
      _lastOk = ref.read(clockProvider)();
      if (r.gone) {
        _onGone();
      } else if (r.envelope case final env?) {
        await _apply(env);
      }
    } catch (_) {
      // Gagal ambil (jaringan, timeout, amplop rusak = 502): hanya hitungan, data terakhir tetap.
      if (_disposed || _role == null || _committing || epoch != _epoch || code != _code) return;
      _failures++;
    } finally {
      _fetching = false;
      if (!_disposed) {
        _publish();
        _schedule();
      }
    }
  }

  /// 404 / `gen` lain: host kehilangan sesi live seperti 3.10 (mode sendiri, turnamen lokal tidak disentuh);
  /// co-host `gone` dan berhenti.
  void _onGone() {
    if (_role == SyncRole.host) {
      ref.read(liveSessionProvider.notifier).set(null);
    } else {
      _status = SyncStatus.gone;
      _stopPolling();
    }
  }

  /// 22.5.1 + 22.5.3: `gen` dulu, lalu `hostKey` (host) / status slot (co-host), lalu payload. [latest] diisi kalau
  /// payload lolos cek; diadopsi kalau `rev` lebih baru.
  Future<_Applied> _apply(LiveEnvelope env) async {
    if (_role == SyncRole.coHost) return _applyCoHost(env, _cred!);
    final s = _session;
    if (s == null) return (latest: null, halt: _Halt.gone);
    return _applyHost(env, s);
  }

  Future<_Applied> _applyHost(LiveEnvelope env, LiveSession s) async {
    final otherKey = env.hostKey != _hostKeyOf(s.token);
    // `gen` lain, atau sesi lama tanpa `gen` yang melihat kunci host lain: live ini tidak bisa dipastikan sama → seperti
    // 404, bukan pelepasan (I-CH9, security #1).
    if ((s.gen != null && env.gen != s.gen) || (s.gen == null && otherKey)) {
      _onGone();
      return (latest: null, halt: _Halt.gone);
    }
    if (otherKey) {
      await onHostKeyChanged(env);
      return (latest: null, halt: _Halt.gone);
    }
    _meta = env.meta;
    _hostApp = env.hostApp;
    _lastEnvelope = env;
    final local = _localOf(s.tournamentId);
    ActiveTournament? latest;
    var adopted = false;
    if (local != null) {
      switch (RemoteCheck.verdict(local, env.payload, _appVersion, tournamentId: s.tournamentId)) {
        case RemoteOk(:final decoded):
          latest = decoded;
          if (_rev == null || env.rev > _rev!) {
            _rev = env.rev;
            await _adopt(decoded);
            adopted = true;
          }
        case RemoteInvalid():
          _rejectInvalid(s);
          return (latest: null, halt: _Halt.invalidData);
      }
    }
    if (_disposed) return (latest: latest, halt: null);
    // Sesi terakhir dibaca ulang: adopsi bisa sudah memicu perubahan lain. Daftar co-host dari amplop menggantikan
    // yang tersimpan (termasuk `dead`); kosong → mode sendiri lewat `_onSession`.
    final now = _session;
    if (now == null) return (latest: latest, halt: null);
    final refs = [for (final c in env.cohosts) CoHostRef(slot: c.slot, id: c.id, dead: c.dead)];
    final sentAt = adopted ? DateTime.fromMillisecondsSinceEpoch(env.at) : now.sentAt;
    final next = now.copyWith(coHosts: refs, gen: now.gen ?? env.gen, sentAt: sentAt);
    if (!listEquals(next.coHosts, now.coHosts) || next.gen != now.gen || next.sentAt != now.sentAt) {
      ref.read(liveSessionProvider.notifier).set(next);
    }
    return (latest: latest, halt: null);
  }

  Future<_Applied> _applyCoHost(LiveEnvelope env, CoHostCredential cred) async {
    if (!_genSeen) {
      _genSeen = true;
      _coGen = env.gen;
    } else if (env.gen != _coGen) {
      _onGone();
      return (latest: null, halt: _Halt.gone);
    }
    _meta = env.meta;
    _hostApp = env.hostApp;
    final own = env.cohosts.where((c) => c.id == cred.id).firstOrNull;
    _status = own == null
        ? SyncStatus.revoked
        : own.dead
        ? SyncStatus.dead
        : !sameMinor(env.hostApp, _appVersion)
        ? SyncStatus.versionMismatch
        : SyncStatus.live;
    if (own != null && !own.dead && env.handover == own.slot && _claimedMeta != env.meta) {
      _claimedMeta = env.meta;
      // Kait klaim tidak boleh mematikan sync (security #5): error ditelan.
      unawaited(Future.sync(() => onHandover(env, own.slot)).catchError((Object _) {}));
    }
    // Co-host tidak punya salinan sendiri: hanya langkah 2 (decode + `canEncode`); relay sudah menegakkan versi dan
    // `tid` (22.5.3 "Co-host").
    final decoded = TournamentCodec.decode(env.payload);
    if (decoded == null || !TournamentCodec.canEncode(decoded)) {
      if (_status == SyncStatus.live || _status == SyncStatus.versionMismatch) _status = SyncStatus.unreadable;
      return (latest: null, halt: null);
    }
    if (_rev == null || env.rev > _rev!) {
      _rev = env.rev;
      _tournamentId ??= decoded.tournament.id;
      await _adopt(decoded);
    }
    return (latest: decoded, halt: null);
  }

  /// Host: jawaban undang (R2, R9; 22.8 "dari jawaban", keputusan review CH-6). Ambil yang sedang jalan dibuang
  /// (daftar co-host lama tidak kembali). [wrotePayload] (R2, R9 pertama): `rev`/`meta` jawaban dipasang selama sync
  /// belum tahu `rev`, supaya ambil pertama tidak mengadopsi ulang payload undangan (menimpa perubahan selama undang)
  /// dan commit pertama tidak lewat 22.5.2 langkah 2. Undang berikutnya tidak menyentuh `rev` (co-host bisa sudah
  /// menulis).
  void acceptInvite({required int? rev, required int? meta, required bool wrotePayload}) {
    if (_disposed || _role != SyncRole.host) return;
    _epoch++;
    if (!wrotePayload || _rev != null || rev == null || meta == null) return;
    _rev = rev;
    _meta = meta;
  }

  /// Host: amplop jawaban R10/R11 (cabut, 22.8) atau ambil dialog serah diproses seperti hasil ambil (adopsi + cek
  /// sempit + `coHosts`). Hasil ambil yang sedang berjalan dibuang supaya daftar lama tidak kembali (I-CH2).
  Future<void> adoptEnvelope(LiveEnvelope env) async {
    if (_disposed || _role != SyncRole.host) return;
    _epoch++;
    await _apply(env);
    _publish();
  }

  String _hostKeyOf(String token) {
    if (_ownHostKeyOf != token) {
      _ownHostKey = sha256Hex(token).substring(0, 8);
      _ownHostKeyOf = token;
    }
    return _ownHostKey!;
  }

  /// Slot yang memegang turnamen [id] (22.4a): aktif, lalu terakhir.
  ActiveTournament? _localOf(String id) {
    final active = ref.read(tournamentProvider);
    if (active?.tournament.id == id) return active;
    final last = ref.read(lastFinishedProvider);
    return last?.tournament.id == id ? last : null;
  }

  Future<void> _adopt(ActiveTournament next) async {
    final ctl = ref.read(tournamentProvider.notifier);
    if (_role == SyncRole.coHost || ref.read(tournamentProvider)?.tournament.id == next.tournament.id) {
      ctl.adoptRemote(next);
    } else {
      await ctl.adoptArchived(next);
    }
  }

  /// Data relay tidak sah di HP host (22.5.3, 19N): tidak diadopsi, mode sendiri, toast, lalu salinan host menimpa relay
  /// (R5 mencabut semua co-host). Turnamen di slot terakhir lewat `LiveSession.takeover` (dikirim CH-6).
  void _rejectInvalid(LiveSession s) {
    final archived = ref.read(tournamentProvider)?.tournament.id != s.tournamentId;
    ref.read(liveSessionProvider.notifier).set(s.copyWith(coHosts: const [], takeover: archived ? true : null));
    ref.read(invalidDataNoticeProvider.notifier).state++;
    if (!archived) unawaited(ref.read(liveHostProvider.notifier).takeover());
  }

  void _publish() {
    if (_disposed) return;
    final role = _role;
    ref.read(sharedSyncViewProvider.notifier).state = role == null
        ? null
        : SharedSyncView(role: role, status: _status, offline: _failures >= 2, lastOk: _lastOk, hostApp: _hostApp);
  }

  // ---- kirim (22.5.2) --------------------------------------------------------------------------------------------

  /// Hanya dipanggil `TournamentController._commit` di mode bersama (jebakan 22.13 #2). Diterima → sync sendiri yang
  /// memasang [next] lewat `adoptRemote`/`adoptArchived` (I-CH1), lalu `saved`. Tidak ada kirim ulang otomatis (C4).
  Future<CommitResult> commit({
    required ActiveTournament base,
    required ActiveTournament next,
    required CommitAction action,
  }) async {
    if (_committing) return CommitResult.busy;
    if (!TournamentCodec.canEncode(next)) return CommitResult.invalid;
    final code = _code;
    if (_role == null || code == null) return CommitResult.invalid;
    // Co-host tanpa sesi tab (masuk sebagai penonton): tidak ada kredensial tulis, jangan kirim `T.` (security #2).
    if (_role == SyncRole.coHost && (_cred?.session.isEmpty ?? true)) return CommitResult.invalid;
    _committing = true;
    _epoch++;
    try {
      return await _send(code, base, next, action);
    } catch (_) {
      // Timeout / jaringan / jawaban rusak: relay mungkin sudah menerima; pengulangan memakai aturan byte-sama.
      return CommitResult.offline;
    } finally {
      _committing = false;
      _epoch++;
      _publish();
    }
  }

  Future<CommitResult> _send(String code, ActiveTournament base, ActiveTournament next, CommitAction action) async {
    // Langkah 2: `rev` belum diketahui (app baru dibuka) → ambil + adopsi dulu, pengguna mengulang dengan dasar benar.
    if (_rev == null) {
      final r = await _relay.fetchShared(code, since: 0, meta: 0).timeout(timeout);
      if (r.gone) {
        _onGone();
        return CommitResult.gone;
      }
      final applied = await _apply(r.envelope!);
      return _halted(applied.halt, action, base) ??
          CommitResult.stale(ConflictOutcome.after(action, applied.latest ?? base, base));
    }
    final payload = TournamentCodec.encode(next);
    final bearer = _role == SyncRole.host ? _session!.token : _cred!.bearer;
    final result = await _relay.write(code, bearer, payload, ifMatch: _rev!).timeout(timeout);
    switch (result) {
      case LiveOk(:final value):
        _rev = value.rev;
        await _adopt(next);
        final s = _session;
        if (_role == SyncRole.host && s != null) {
          ref.read(liveSessionProvider.notifier).set(s.sent(DateTime.fromMillisecondsSinceEpoch(value.at)));
        }
        return CommitResult.saved;
      case LiveConflict(:final latest):
        final applied = await _apply(latest);
        if (_halted(applied.halt, action, base) case final halt?) return halt;
        // Tulisan sebelumnya sampai walau balasannya hilang (timeout): bukan bentrok.
        if (latest.payload == payload) return CommitResult.saved;
        return CommitResult.stale(ConflictOutcome.after(action, applied.latest ?? base, base));
      case LiveRefused(:final reason):
        return _refused(code, reason, action, base);
    }
  }

  /// Data tidak sah: perubahan pengguna tidak tersimpan, isian tetap (Input Skor: "simpan lagi") karena HP host kini
  /// mode sendiri dan ulangannya tersimpan lokal.
  static CommitResult? _halted(_Halt? halt, CommitAction action, ActiveTournament base) => switch (halt) {
    null => null,
    _Halt.gone => CommitResult.gone,
    _Halt.invalidData => CommitResult.stale(ConflictOutcome.after(action, base, base)),
  };

  Future<CommitResult> _refused(String code, LiveRefusal reason, CommitAction action, ActiveTournament base) async {
    switch (reason) {
      case LiveRefusal.gone:
        _onGone();
        return CommitResult.gone;
      case LiveRefusal.tooLarge:
        return CommitResult.tooLarge;
      case LiveRefusal.version:
        if (_role == SyncRole.coHost) _status = SyncStatus.versionMismatch;
        return CommitResult.versionMismatch;
      case LiveRefusal.forbidden when _role == SyncRole.host:
        // 403 host: kunci host mungkin sudah berpindah (serah). Satu GET menentukan (jebakan 22.13 #21).
        final r = await _relay.fetchShared(code, since: 0, meta: 0).timeout(timeout);
        if (r.gone) {
          _onGone();
          return CommitResult.gone;
        }
        if (_halted((await _apply(r.envelope!)).halt, action, base) case final halt?) return halt;
        // `gen` dan `hostKey` sama tapi token ditolak: sesi live mati (pola 3.10) → mode sendiri.
        _onGone();
        return CommitResult.gone;
      case LiveRefusal.revoked || LiveRefusal.tournament || LiveRefusal.forbidden:
        // `409 tournament` = baca saja seperti dicabut (hanya bug).
        if (_role == SyncRole.coHost) _status = SyncStatus.revoked;
        return CommitResult.revoked;
      case LiveRefusal.dead:
        if (_role == SyncRole.coHost) _status = SyncStatus.dead;
        return CommitResult.dead;
      case LiveRefusal.needPin:
        return CommitResult.needPin;
      default:
        return CommitResult.invalid;
    }
  }
}

final sharedSyncProvider = NotifierProvider<SharedSyncController, bool>(SharedSyncController.new);
