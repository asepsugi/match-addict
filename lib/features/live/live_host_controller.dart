import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../services/live/live_relay.dart';
import '../../services/storage/tournament_codec.dart';
import '../schedule/tournament_controller.dart';
import 'co_host_mode.dart';
import 'handover.dart';
import 'shared_sync.dart';

/// Relay live score; di-override test dengan `MockClient`.
final liveRelayProvider = Provider<LiveRelay>((ref) => LiveRelay());

/// Sesi live HP host (kunci Hive `live`). Satu pemilik untuk [LiveHostController] dan [SharedSyncController]: sync
/// memperbarui `coHosts`/`gen`/`sentAt` dari amplop (22.5.1), live host mengikutinya. Setiap perubahan disimpan.
class LiveSessionController extends Notifier<LiveSession?> {
  @override
  LiveSession? build() => ref.read(tournamentStoreProvider).loadLive();

  void set(LiveSession? session) {
    state = session;
    unawaited(ref.read(tournamentStoreProvider).saveLive(session));
  }
}

final liveSessionProvider = NotifierProvider<LiveSessionController, LiveSession?>(LiveSessionController.new);

/// Live turnamen aktif di HP host, untuk menu ⋯ dan sheet Live score (12a–12g).
class LiveHost {
  final String code;
  final DateTime? sentAt;

  /// Kiriman terakhir gagal (tidak ada internet); dicoba lagi tiap 30 detik dan tiap ada perubahan.
  final bool waiting;

  const LiveHost({required this.code, this.sentAt, this.waiting = false});

  String get link => LiveRelay.link(code);
}

/// Hasil [LiveHostController.start]: gagal karena data melewati batas relay (toast 12s) dibedakan dari gagal lain
/// (tidak ada internet, toast 12g).
enum LiveStartResult { started, tooLarge, failed }

/// Hasil undang co-host (22.8): [offline] = toast 24d, [tooLarge] = toast 24e (413), [failed] = relay menolak hal lain
/// (`409 full` tidak mungkin dari UI). Selain [invited] tidak ada yang berubah.
enum CoHostInviteStatus { invited, offline, tooLarge, failed }

/// Hasil [LiveHostController.inviteCoHost]. [invite] (token `T` + PIN) hanya untuk sheet undangan 24f, tidak disimpan
/// di mana pun (I-CH4).
class CoHostInviteResult {
  final CoHostInviteStatus status;
  final String? code;
  final CoHostInvite? invite;
  const CoHostInviteResult(this.status, {this.code, this.invite});

  /// Link co-host untuk QR dan Bagikan; PIN tidak pernah di link (keputusan 171).
  String? get link => code == null || invite == null ? null : LiveRelay.coHostLink(code!, invite!.token);
}

/// Hasil cabut co-host online (R10/R11): [offline] = toast 24m, tidak ada yang berubah.
enum CoHostRevokeStatus { done, offline, failed }

/// Mengirim turnamen aktif ke relay setiap kali berubah, selama live-nya menyala. Null = turnamen aktif
/// tidak sedang live. Harus hidup sepanjang app (didengar `MabarApp`), bukan hanya selama layar Jadwal
/// terbuka: skor juga diisi dari Input Skor, dan resume dari Beranda harus langsung mengirim lagi.
class LiveHostController extends Notifier<LiveHost?> {
  bool _sending = false;
  bool _dirty = false;
  bool _waiting = false;
  bool _disposed = false;
  Timer? _retry;

  /// Kiriman R5 yang sedang berjalan; undang menunggunya (R5 yang mendarat sesudah R9 mencabut co-host baru, I-CH5).
  Completer<void>? _inFlight;

  /// Undang berjalan: kiriman tanpa syarat ditahan sampai daftar co-host tersimpan.
  bool _inviting = false;
  bool _flushingTrash = false;

  static const retryDelay = Duration(seconds: 30);

  LiveRelay get _relay => ref.read(liveRelayProvider);

  /// Mode co-host (`#/co/…`) yang belum dipromosikan lewat klaim serah.
  bool get _unpromotedCoHost => ref.read(coHostLinkProvider) != null && !ref.read(coHostPromotedProvider);

  /// Null setelah controller dibuang: balasan relay yang datang terlambat tidak boleh membaca container mati. Sesi
  /// `claim: true` (host baru hasil serah yang belum dikonfirmasi relay) tidak dimuat: tokennya belum tentu berlaku dan
  /// `_onTournament` bisa menghapus live milik host baru (22.6, dba (e)); hanya boot klaim (22.8a langkah 6) yang
  /// menyelesaikannya.
  LiveSession? get _session {
    if (_disposed) return null;
    final s = ref.read(liveSessionProvider);
    return s == null || s.claim ? null : s;
  }

  /// Mode bersama (22.1): payload sudah ada di relay lewat tulisan bersyarat, jadi tidak ada `_send` dan tidak ada
  /// "Menunggu internet" (jebakan 22.13 #16).
  bool get _shared => _session?.coHosts.isNotEmpty ?? false;

  @override
  LiveHost? build() {
    ref.onDispose(() {
      _disposed = true;
      _retry?.cancel();
    });
    ref.listen(tournamentProvider, (_, next) => _onTournament(next));
    // Sesi bisa diubah sync (daftar co-host, `gen`, live hilang): tampilan ikut.
    ref.listen(liveSessionProvider, (prev, next) {
      if (next == null) _clearRetry();
      state = _view();
      // Takeover turnamen di slot terakhir (cabut semua tanpa internet, data tidak sah 22.5.3): salinan host menimpa
      // relay saat online (22.4a).
      if (next != null && next.takeover && !(prev?.takeover ?? false)) unawaited(_send());
    });
    // Sync bersama hidup selama live host hidup (di layar mana pun, 22.4a); di mode sendiri ia diam.
    ref.listen(sharedSyncProvider, (_, __) {});
    // App dibuka ulang: perubahan yang belum sempat terkirim sebelum app ditutup ikut terkirim sekarang, termasuk
    // takeover slot terakhir yang tertunda.
    final s = _session;
    if (s != null && _target(s) != null) Future.microtask(_send);
    // Live turnamen yang dibuang tanpa internet (22.6).
    if (ref.read(tournamentStoreProvider).loadLiveTrash().isNotEmpty) Future.microtask(_flushTrash);
    return _view();
  }

  bool _isLive(ActiveTournament? active) => active != null && active.tournament.id == _session?.tournamentId;

  /// Turnamen yang dikirim R5: slot aktif (3.10), atau slot terakhir selama takeover tertunda (22.4a: `_isLive` hanya
  /// melihat slot aktif).
  ActiveTournament? _target(LiveSession s) {
    final active = ref.read(tournamentProvider);
    if (active?.tournament.id == s.tournamentId) return active;
    if (!s.takeover) return null;
    final last = ref.read(lastFinishedProvider);
    return last?.tournament.id == s.tournamentId ? last : null;
  }

  LiveHost? _view() {
    final s = _session;
    if (s == null || !_isLive(ref.read(tournamentProvider))) return null;
    return LiveHost(code: s.code, sentAt: s.sentAt, waiting: _waiting && !_shared);
  }

  void _onTournament(ActiveTournament? next) {
    final s = _session;
    if (s == null) return;
    if (_isLive(next)) {
      unawaited(_send());
    } else if (next != null && ref.read(lastFinishedProvider)?.tournament.id != s.tournamentId) {
      // Turnamen live-nya dibuang ("Hapus & mulai baru"): link ikut berhenti. Kalau tidak ada internet, data
      // di relay terhapus sendiri setelah 3 hari. Selesai lewat Bagikan tidak masuk sini: turnamennya pindah
      // ke Turnamen terakhir dan live tetap menampilkan hasilnya. Gagal karena jaringan → `liveTrash`, dihapus saat
      // app mulai lagi / kiriman berikutnya berhasil (22.6, 19.4 e): co-host melihat "Live tidak ditemukan".
      unawaited(_deleteOrTrash(s.code, s.token));
      _setSession(null);
    }
    state = _view();
  }

  void _setSession(LiveSession? session) {
    // Balasan relay yang datang setelah controller dibuang (test, hot restart) tidak menyentuh simpanan lagi.
    if (_disposed) return;
    if (session == null) _clearRetry();
    ref.read(liveSessionProvider.notifier).set(session);
  }

  void _clearRetry() {
    _retry?.cancel();
    _retry = null;
    _waiting = false;
  }

  /// Mulai live untuk turnamen aktif (dialog 12b). [LiveStartResult.tooLarge] = relay menjawab 413 (keputusan 157,
  /// tanpa coba ulang); [LiveStartResult.failed] = tidak ada internet atau relay menolak karena hal lain.
  Future<LiveStartResult> start() async {
    // HP co-host sebelum promosi serah tidak memulai live sendiri (security #1, review CH-7).
    if (_unpromotedCoHost) return LiveStartResult.failed;
    final active = ref.read(tournamentProvider);
    if (active == null) return LiveStartResult.failed;
    try {
      final created = await _relay.create(TournamentCodec.encode(active));
      _setSession(
        LiveSession(
          tournamentId: active.tournament.id,
          code: created.code,
          token: created.token,
          sentAt: ref.read(clockProvider)(),
          // Generasi DO (I-CH9) dari R1; relay 3.10 tidak mengirimnya → diisi amplop pertama (22.5.1).
          gen: created.gen,
        ),
      );
    } on LiveRelayException catch (e) {
      return e.status == 413 ? LiveStartResult.tooLarge : LiveStartResult.failed;
    } catch (_) {
      return LiveStartResult.failed;
    }
    if (_disposed) return LiveStartResult.started;
    state = _view();
    // Skor yang masuk selama permintaan berjalan.
    if (!identical(active, ref.read(tournamentProvider))) unawaited(_send());
    return LiveStartResult.started;
  }

  /// Hentikan live (dialog 12e): data di relay dihapus saat itu juga. False = tidak ada internet; live tetap
  /// menyala supaya "Link tidak bisa dibuka lagi" benar.
  Future<bool> stop() async {
    final s = _session;
    if (s == null) return true;
    try {
      await _relay.delete(s.code, s.token);
    } on LiveRelayException catch (e) {
      // 403: token host mungkin sudah berpindah (serah, jebakan 22.13 #21) → pelepasan; selain itu seperti 3.10.
      if (e.status == 403 && await _handover.releaseIfHandedOver()) return true;
      return false;
    } catch (_) {
      return false;
    }
    if (_disposed) return true;
    _setSession(null);
    state = _view();
    return true;
  }

  HandoverController get _handover => ref.read(handoverProvider.notifier);

  /// Kirim tanpa syarat sekarang (R5 = takeover, I-CH5): dipakai sync setelah data relay tidak sah (22.5.3), saat
  /// sesi sudah kembali ke mode sendiri.
  Future<void> takeover() => _send();

  /// Satu kiriman berjalan sekaligus; perubahan selama itu dikirim sesudahnya sebagai keadaan terbaru.
  Future<void> _send() async {
    final s = _session;
    if (s == null || s.coHosts.isNotEmpty) return;
    final target = _target(s);
    if (target == null) return;
    if (_sending || _inviting) {
      _dirty = true;
      return;
    }
    _sending = true;
    _dirty = false;
    final inFlight = _inFlight = Completer<void>();
    var sent = false;
    try {
      await _relay.push(s.code, s.token, TournamentCodec.encode(target));
      if (_session?.code == s.code) {
        _waiting = false;
        sent = true;
        // Sesi terbaru, bukan `s`: sync bisa sudah mengubah daftar co-host selama kiriman berjalan. Relay kini =
        // salinan host, jadi takeover yang tertunda selesai.
        final now = _session!.sent(ref.read(clockProvider)());
        _setSession(now.takeover ? now.copyWith(takeover: false) : now);
      }
    } on LiveRelayException catch (e) {
      // 404: terhapus di relay (3 hari tanpa perubahan); 403: token tidak cocok lagi. Live-nya sudah mati,
      // jadi menu kembali menawarkan "Mulai" dengan link baru. 403 bisa juga berarti live sudah diserahkan
      // (`hostKey` lain, 22.8a): pelepasan, bukan sekadar sesi null.
      if (e.status == 403 && _session?.code == s.code && await _handover.releaseIfHandedOver()) {
        // Dilepas: sesi dan turnamen sudah dibereskan pelepasan.
      } else if ((e.status == 404 || e.status == 403) && _session?.code == s.code) {
        _setSession(null);
      } else if (e.status == 413) {
        // Payload melewati batas relay: koneksinya sehat, jadi bukan "Menunggu internet" dan tidak ada retry
        // berkala (tiap coba mengunggah ±256 KB lagi). Penonton tetap melihat kiriman sah terakhir; perubahan
        // berikutnya mencoba lagi (keputusan 156, security #5).
      } else {
        _scheduleRetry();
      }
    } on UnreadableTournamentError {
      // Bentuk tidak terbaca (TournamentCodec.encode): penonton tetap melihat kiriman sah terakhir; perubahan
      // berikutnya mencoba lagi, tanpa retry berkala.
    } catch (_) {
      _scheduleRetry();
    } finally {
      _sending = false;
      _inFlight = null;
      inFlight.complete();
    }
    if (_disposed) return;
    state = _view();
    if (sent) unawaited(_flushTrash());
    if (_dirty) unawaited(_send());
  }

  // ---- co-host (22.8) --------------------------------------------------------------------------------------------

  /// Undang co-host (24b/24c). Live mati → R2 (live baru + Co-host 1 + PIN dalam satu permintaan); live menyala → R9,
  /// dengan payload hanya kalau belum ada co-host (relay menulisnya seperti R5). Berhasil → `coHosts` tersimpan
  /// (mode bersama). PIN hanya di hasil, untuk sheet.
  Future<CoHostInviteResult> inviteCoHost() async {
    if (_unpromotedCoHost) return const CoHostInviteResult(CoHostInviteStatus.failed);
    final active = ref.read(tournamentProvider);
    final s = _session;
    // Sesi milik turnamen lain (slot terakhir, co-host sudah dicabut saat mulai baru tanpa serah, 22.4a): turnamen aktif
    // belum live, jadi undang = live baru seperti `start()`; live lama dibiarkan (hasil tetap terbaca, hilang 3 hari).
    final foreign = s != null && !_isLive(active) && s.coHosts.isEmpty && !s.takeover;
    if (s == null || foreign) {
      if (active == null) return const CoHostInviteResult(CoHostInviteStatus.failed);
      return _createWithCoHost(active);
    }
    if (_inviting) return const CoHostInviteResult(CoHostInviteStatus.failed);
    _inviting = true;
    try {
      // R5 tanpa syarat yang masih berjalan lalu mendarat sesudah R9 akan mencabut co-host baru (I-CH5).
      while (_inFlight != null) {
        await _inFlight!.future;
      }
      final now = _session;
      if (now == null || now.code != s.code) return const CoHostInviteResult(CoHostInviteStatus.failed);
      final first = now.coHosts.isEmpty;
      String? payload;
      if (first) {
        if (!_isLive(ref.read(tournamentProvider))) return const CoHostInviteResult(CoHostInviteStatus.failed);
        payload = TournamentCodec.encode(ref.read(tournamentProvider)!);
      }
      final LiveResult<LiveInvite> r;
      try {
        r = await _relay.invite(now.code, now.token, payload: payload);
      } on LiveRelayException catch (e) {
        return CoHostInviteResult(e.status == 413 ? CoHostInviteStatus.tooLarge : CoHostInviteStatus.failed);
      } catch (_) {
        return const CoHostInviteResult(CoHostInviteStatus.offline);
      }
      switch (r) {
        case LiveOk(:final value):
          final latest = _session;
          if (_disposed || latest == null || latest.code != now.code) {
            return const CoHostInviteResult(CoHostInviteStatus.failed);
          }
          final refs = [
            for (final c in latest.coHosts)
              if (c.slot != value.invite.slot) c,
            CoHostRef(slot: value.invite.slot, id: value.invite.token.substring(0, 4)),
          ]..sort((a, b) => a.slot.compareTo(b.slot));
          var next = latest.copyWith(coHosts: refs, gen: latest.gen ?? value.gen);
          // Payload pertama ditulis relay sebagai kiriman host: "Terkirim" ikut.
          if (first) next = next.sent(ref.read(clockProvider)());
          _waiting = false;
          _retry?.cancel();
          _retry = null;
          _setSession(next);
          ref.read(sharedSyncProvider.notifier).acceptInvite(rev: value.rev, meta: value.meta, wrotePayload: first);
          return CoHostInviteResult(CoHostInviteStatus.invited, code: now.code, invite: value.invite);
        case LiveRefused(reason: LiveRefusal.tooLarge):
          return const CoHostInviteResult(CoHostInviteStatus.tooLarge);
        case LiveRefused(reason: LiveRefusal.forbidden):
          await _handover.releaseIfHandedOver();
          return const CoHostInviteResult(CoHostInviteStatus.failed);
        case LiveRefused() || LiveConflict():
          return const CoHostInviteResult(CoHostInviteStatus.failed);
      }
    } finally {
      _inviting = false;
      // Perubahan yang ditahan selama undang: mode sendiri (undang gagal) mengirimnya sekarang; mode bersama diam.
      if (!_disposed && _dirty) unawaited(_send());
    }
  }

  Future<CoHostInviteResult> _createWithCoHost(ActiveTournament active) async {
    // Ketuk ganda: R2 kedua akan membuat live lain.
    if (_inviting) return const CoHostInviteResult(CoHostInviteStatus.failed);
    _inviting = true;
    try {
      final created = await _relay.create(TournamentCodec.encode(active), coHost: true);
      final invite = created.cohost;
      if (invite == null) return const CoHostInviteResult(CoHostInviteStatus.failed);
      _setSession(
        LiveSession(
          tournamentId: active.tournament.id,
          code: created.code,
          token: created.token,
          sentAt: ref.read(clockProvider)(),
          coHosts: [CoHostRef(slot: invite.slot, id: invite.token.substring(0, 4))],
          gen: created.gen,
        ),
      );
      if (_disposed) return CoHostInviteResult(CoHostInviteStatus.invited, code: created.code, invite: invite);
      ref.read(sharedSyncProvider.notifier).acceptInvite(rev: created.rev, meta: created.meta, wrotePayload: true);
      state = _view();
      return CoHostInviteResult(CoHostInviteStatus.invited, code: created.code, invite: invite);
    } on LiveRelayException catch (e) {
      return CoHostInviteResult(e.status == 413 ? CoHostInviteStatus.tooLarge : CoHostInviteStatus.failed);
    } catch (_) {
      return const CoHostInviteResult(CoHostInviteStatus.offline);
    } finally {
      _inviting = false;
    }
  }

  /// Cabut satu co-host (24k), termasuk baris "Link mati": R10.
  Future<CoHostRevokeStatus> revokeCoHost(int slot) => _revoke((s) => _relay.revoke(s.code, s.token, slot));

  /// Cabut semua online (24l): R11. Tanpa internet → [CoHostRevokeStatus.offline], tidak ada yang berubah (A-2);
  /// jalur tanpa internet = [revokeAllOffline].
  Future<CoHostRevokeStatus> revokeAllCoHosts() => _revoke((s) => _relay.revokeAll(s.code, s.token));

  /// Jawaban R10/R11 = amplop terbaru: diadopsi lewat sync dulu (tulisan co-host terakhir tidak hilang), lalu
  /// `coHosts` dari amplop; kosong → mode sendiri.
  Future<CoHostRevokeStatus> _revoke(Future<LiveResult<LiveEnvelope>> Function(LiveSession s) request) async {
    final s = _session;
    if (s == null) return CoHostRevokeStatus.failed;
    final LiveResult<LiveEnvelope> r;
    try {
      r = await request(s);
    } on LiveRelayException {
      return CoHostRevokeStatus.failed;
    } catch (_) {
      return CoHostRevokeStatus.offline;
    }
    if (_disposed || _session?.code != s.code) return CoHostRevokeStatus.failed;
    switch (r) {
      case LiveOk(:final value):
        await ref.read(sharedSyncProvider.notifier).adoptEnvelope(value);
        return CoHostRevokeStatus.done;
      case LiveRefused(reason: LiveRefusal.gone):
        // Live sudah hilang di relay: co-host ikut hilang, sesi null seperti 3.10.
        _setSession(null);
        return CoHostRevokeStatus.done;
      case LiveRefused(reason: LiveRefusal.forbidden):
        return await _handover.releaseIfHandedOver() ? CoHostRevokeStatus.done : CoHostRevokeStatus.failed;
      case LiveRefused() || LiveConflict():
        return CoHostRevokeStatus.failed;
    }
  }

  /// Cabut semua tanpa internet (24ae, 19F): `coHosts = []` seketika, mode sendiri. Turnamen aktif: kiriman tanpa
  /// syarat (R5 = takeover) dicoba sekarang lalu tiap 30 detik / tiap perubahan; turnamen di slot terakhir:
  /// `takeover: true` (bertahan setelah app ditutup), dikirim dengan salinan slot terakhir saat online.
  void revokeAllOffline() {
    final s = _session;
    if (s == null || s.coHosts.isEmpty) return;
    final archived = ref.read(tournamentProvider)?.tournament.id != s.tournamentId;
    _setSession(s.copyWith(coHosts: const [], takeover: archived ? true : null));
    if (!archived) unawaited(_send());
  }

  /// Mulai turnamen baru tanpa serah (dialog lama / slot `null`, 22.8 baris "Buang turnamen / Mulai turnamen tanpa
  /// serah"). Turnamen berjalan: tidak ada apa-apa di sini, live dihapus (R12) saat turnamen baru menggantikannya.
  /// Turnamen di slot terakhir (atau diakhiri dan akan ditutup): R11, live tetap; tanpa internet → [revokeAllOffline].
  Future<void> startWithoutHandover() async {
    final s = _session;
    if (s == null || s.coHosts.isEmpty) return;
    final active = ref.read(tournamentProvider);
    if (active?.tournament.id == s.tournamentId && !active!.tournament.isFinished) return;
    if (await revokeAllCoHosts() == CoHostRevokeStatus.offline) revokeAllOffline();
  }

  Future<void> _deleteOrTrash(String code, String token) async {
    try {
      await _relay.delete(code, token);
    } on LiveRelayException catch (e) {
      // 403/404: tidak ada yang perlu dihapus lagi (token tidak berlaku / live sudah hilang).
      if (e.status != 403 && e.status != 404) await _trash(code, token);
    } catch (_) {
      await _trash(code, token);
    }
  }

  Future<void> _trash(String code, String token) async {
    if (_disposed) return;
    final store = ref.read(tournamentStoreProvider);
    await store.saveLiveTrash([
      for (final e in store.loadLiveTrash())
        if (e.code != code) e,
      (code: code, token: token),
    ]);
  }

  /// Hapus live di `liveTrash` (22.6): 204/403/404 → entri dibuang; jaringan → tetap untuk kesempatan berikutnya.
  Future<void> _flushTrash() async {
    if (_disposed || _flushingTrash) return;
    final store = ref.read(tournamentStoreProvider);
    final entries = store.loadLiveTrash();
    if (entries.isEmpty) return;
    _flushingTrash = true;
    final done = <String>{};
    try {
      for (final e in entries) {
        try {
          await _relay.delete(e.code, e.token);
          done.add(e.code);
        } on LiveRelayException catch (x) {
          if (x.status == 403 || x.status == 404) done.add(e.code);
        } catch (_) {
          // Masih tanpa internet: sisanya dicoba lain kali.
          break;
        }
      }
      if (_disposed || done.isEmpty) return;
      await store.saveLiveTrash([
        for (final e in store.loadLiveTrash())
          if (!done.contains(e.code)) e,
      ]);
    } finally {
      _flushingTrash = false;
    }
  }

  void _scheduleRetry() {
    if (_disposed) return;
    _waiting = true;
    _retry ??= Timer(retryDelay, () {
      _retry = null;
      unawaited(_send());
    });
  }
}

final liveHostProvider = NotifierProvider<LiveHostController, LiveHost?>(LiveHostController.new);
