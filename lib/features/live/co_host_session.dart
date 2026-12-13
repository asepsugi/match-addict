import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../services/live/co_host.dart';
import '../../services/live/live_relay.dart';
import '../../services/live/tab_session.dart' hide CoHostCredential;
import '../../services/storage/co_host_store.dart';
import '../../services/storage/tournament_codec.dart';
import '../schedule/tournament_controller.dart';
import 'live_host_controller.dart';
import 'open_home.dart';
import 'shared_sync.dart';

/// Link co-host `#/co/KODE-T` yang dibaca `main()` (22.7). Null = bukan mode co-host (app biasa, host, penonton).
final coHostLinkProvider = Provider<({String code, String token})?>((ref) => null);

/// HP co-host sudah dipromosikan jadi host lewat klaim serah (22.8a); diset CH-13. Sebelum itu HP co-host tidak boleh
/// memulai live atau mengundang (security #1) dan perannya tidak pernah host.
final coHostPromotedProvider = StateProvider<bool>((ref) => false);

/// Sesi tab co-host (`sessionStorage`, 22.7a); di-override test dengan [MemoryTabSession].
final tabSessionProvider = Provider<TabSession>((ref) => TabSession.browser());

/// "Buka Match Addict" / Keluar & mulai baru: muat ulang web di alamat biasa. Di-override test.
final openHomeProvider = Provider<void Function()>((ref) => openHome);

/// Override mode co-host (22.7): kode + `T` dan [CoHostStore] **sebelum** sync mulai, supaya `TournamentController` dan
/// `liveSessionProvider` tidak pernah memuat simpanan HP ini. `tournamentProvider` tetap `TournamentController` biasa
/// (co-host memutasi); `liveCodeProvider` tidak di-override (`LiveViewController` akan mengambil dobel).
List<Override> coHostModeOverrides(({String code, String token}) link, CoHostStore store) => [
  coHostLinkProvider.overrideWithValue(link),
  tournamentStoreProvider.overrideWithValue(store),
];

enum CoHostPhase {
  /// Cek pertama (R14 atau GET) belum kembali (12o).
  loading,

  /// Layar PIN (CH-14), juga setelah sesi tab habis (`401 pin`).
  pin,

  /// Sync berjalan: co-host, atau penonton kalau dicabut / link mati ([CoHostSessionState.notice]).
  joined,

  /// Live tidak ditemukan (12n).
  gone,

  /// Jawaban relay rusak (pola "Live tidak bisa dibuka").
  unreadable,

  /// Cek pertama gagal karena jaringan (12p); dicoba lagi tiap siklus ambil.
  noInternet,
}

/// Alasan masuk sebagai penonton (toast CH-9: "Akses co-host dicabut", "PIN salah 5 kali · link mati").
enum CoHostNotice { revoked, dead }

/// Hasil [CoHostSession.submitPin] untuk layar PIN (CH-14).
enum PinResult {
  ok,

  /// "PIN salah · sisa n kali", n = [CoHostSessionState.pinLeft] dari relay.
  wrong,
  dead,
  revoked,
  gone,

  /// Toast "Tidak ada internet", isian tetap; tidak dihitung salah.
  offline,

  /// Tidak dikirim: PIN belum 4 angka, sedang memeriksa, atau bukan di layar PIN.
  ignored,
}

/// Hasil [CoHostSession.leave].
enum LeaveResult {
  /// Slot dilepas (atau memang sudah tidak aktif): entri tab dihapus, Beranda dibuka.
  left,

  /// Toast "Tidak ada internet · belum keluar", tetap co-host.
  offline,

  /// Sesi tab habis (`401 pin`): layar PIN.
  needPin,
}

@immutable
class CoHostSessionState {
  final CoHostPhase phase;

  /// Nama turnamen untuk layar PIN.
  final String? tournamentName;

  /// Sisa kesempatan PIN dari relay setelah PIN salah; null = belum pernah salah di tab ini.
  final int? pinLeft;

  /// Sedang memeriksa PIN (keypad terkunci) atau mencoba lagi (12r).
  final bool busy;
  final CoHostNotice? notice;

  const CoHostSessionState(this.phase, {this.tournamentName, this.pinLeft, this.busy = false, this.notice});
}

/// Alur masuk, PIN, hello, dan Keluar co-host di satu tempat (22.7a); layar hanya memanggilnya (jebakan 22.13 #2).
class CoHostSession extends Notifier<CoHostSessionState> {
  Timer? _retry;
  bool _disposed = false;

  /// `S` sesi tab yang sedang dipakai (memori); null = belum lewat PIN atau penonton.
  String? _session;

  ({String code, String token}) get _link => ref.read(coHostLinkProvider)!;
  TabSession get _tab => ref.read(tabSessionProvider);
  LiveRelay get _relay => ref.read(liveRelayProvider);
  String get _app => ref.read(appVersionProvider);

  /// Bendera R13/R14 dibaca dari Hive HP ini lewat [CoHostStore] (baca saja).
  bool get _active {
    final store = ref.read(tournamentStoreProvider);
    return store is CoHostStore && store.ownHasRunning();
  }

  @override
  CoHostSessionState build() {
    ref.onDispose(() {
      _disposed = true;
      _retry?.cancel();
    });
    // Sync hidup selama sesi co-host hidup (satu-satunya pengambil, AC-CH3).
    ref.listen(sharedSyncProvider, (_, __) {});
    Future.microtask(_enter);
    return const CoHostSessionState(CoHostPhase.loading);
  }

  void _set(CoHostSessionState next) {
    if (!_disposed) state = next;
  }

  /// Masuk dengan sesi tab kalau ada (R14), selain itu satu GET untuk layar PIN.
  Future<void> _enter() async {
    if (_disposed) return;
    _retry?.cancel();
    final saved = _tab.read(_link.code);
    if (saved != null && saved.t == _link.token) return _enterWithSession(saved.s);
    return _enterWithoutSession();
  }

  /// "Coba lagi" di 12p.
  Future<void> retry() async {
    if (state.phase != CoHostPhase.noInternet || state.busy) return;
    _set(CoHostSessionState(CoHostPhase.noInternet, busy: true, tournamentName: state.tournamentName));
    await _enter();
  }

  Future<void> _enterWithSession(String session) async {
    final link = _link;
    try {
      final r = await _relay
          .hello(link.code, '${link.token}.$session', app: _app, active: _active)
          .timeout(SharedSyncController.timeout);
      if (_disposed) return;
      switch (r) {
        case LiveOk():
          _join(session);
        case LiveRefused(reason: LiveRefusal.needPin):
          // Sesi terbuang (sesi ke-5 atau lewat 24 jam): entri dihapus, layar PIN (cek dicabut/mati lewat GET).
          _tab.clear(link.code);
          await _enterWithoutSession();
        case LiveRefused(reason: LiveRefusal.revoked || LiveRefusal.forbidden):
          _join(session, notice: CoHostNotice.revoked);
        case LiveRefused(reason: LiveRefusal.dead):
          _join(session, notice: CoHostNotice.dead);
        case LiveRefused(reason: LiveRefusal.gone):
          _set(const CoHostSessionState(CoHostPhase.gone));
        case _:
          _offline();
      }
    } on LiveRelayException catch (e) {
      if (!_disposed) e.status == 502 ? _set(const CoHostSessionState(CoHostPhase.unreadable)) : _offline();
    } catch (_) {
      if (!_disposed) _offline();
    }
  }

  /// Tanpa sesi: id dari `T` tidak ada di `cohosts` → penonton "Akses co-host dicabut", entri `dead` → penonton "link
  /// mati"; selain itu layar PIN. Tidak ada jalan ke layar PIN untuk link yang dicabut/dilepas/mati (AC-CH21).
  Future<void> _enterWithoutSession() async {
    final link = _link;
    try {
      final r = await _relay.fetchShared(link.code, since: 0, meta: 0).timeout(SharedSyncController.timeout);
      if (_disposed) return;
      if (r.gone) return _set(const CoHostSessionState(CoHostPhase.gone));
      final env = r.envelope!;
      final own = env.cohosts.where((c) => c.id == link.token.substring(0, 4)).firstOrNull;
      if (own == null) return _join(null, notice: CoHostNotice.revoked);
      if (own.dead) return _join(null, notice: CoHostNotice.dead);
      _set(CoHostSessionState(CoHostPhase.pin, tournamentName: TournamentCodec.decode(env.payload)?.config.name));
    } on LiveRelayException catch (e) {
      if (!_disposed) e.status == 502 ? _set(const CoHostSessionState(CoHostPhase.unreadable)) : _offline();
    } catch (_) {
      if (!_disposed) _offline();
    }
  }

  /// Gagal jaringan di cek pertama: 12p, dicoba lagi pada siklus ambil berikutnya.
  void _offline() {
    _set(CoHostSessionState(CoHostPhase.noInternet, tournamentName: state.tournamentName));
    _retry?.cancel();
    // Coba ulang otomatis memakai jalur tombol: `busy` (bola berputar 12r) selama mencoba.
    _retry = Timer(SharedSyncController.interval, () => unawaited(retry()));
  }

  /// Sync mulai (atau mulai lagi setelah `gone`/PIN ulang). Tanpa sesi = penonton: sync hanya mengambil (GET tanpa
  /// header); semua aksi tulis tidak tampil karena `capabilitiesProvider` = penonton, jadi `bearer` tanpa `S` tidak
  /// pernah terkirim.
  void _join(String? session, {CoHostNotice? notice}) {
    _session = session;
    final link = _link;
    ref
        .read(sharedSyncProvider.notifier)
        .startCoHost(CoHostCredential(code: link.code, token: link.token, session: session ?? ''));
    _set(CoHostSessionState(CoHostPhase.joined, tournamentName: state.tournamentName, notice: notice));
  }

  /// Angka ke-4 di layar PIN → R13 (batas 10 detik). App tidak mengirim PIN yang tidak lengkap (400 tidak dihitung).
  Future<PinResult> submitPin(String pin) async {
    if (state.phase != CoHostPhase.pin || state.busy || !RegExp(r'^\d{4}$').hasMatch(pin)) return PinResult.ignored;
    final link = _link;
    final before = state;
    _set(
      CoHostSessionState(CoHostPhase.pin, tournamentName: before.tournamentName, pinLeft: before.pinLeft, busy: true),
    );
    try {
      final r = await _relay
          .checkPin(link.code, link.token, pin: pin, app: _app, active: _active)
          .timeout(SharedSyncController.timeout);
      if (_disposed) return PinResult.ignored;
      switch (r) {
        case LiveOk(:final value):
          _tab.write(link.code, t: link.token, s: value.session);
          _join(value.session);
          return PinResult.ok;
        case LiveRefused(reason: LiveRefusal.wrongPin, :final left):
          _set(CoHostSessionState(CoHostPhase.pin, tournamentName: before.tournamentName, pinLeft: left));
          return PinResult.wrong;
        case LiveRefused(reason: LiveRefusal.dead):
          _join(null, notice: CoHostNotice.dead);
          return PinResult.dead;
        case LiveRefused(reason: LiveRefusal.revoked || LiveRefusal.forbidden):
          _join(null, notice: CoHostNotice.revoked);
          return PinResult.revoked;
        case LiveRefused(reason: LiveRefusal.gone):
          _set(const CoHostSessionState(CoHostPhase.gone));
          return PinResult.gone;
        case _:
          _set(before);
          return PinResult.offline;
      }
    } catch (_) {
      // Jaringan/timeout: isian tetap, ketuk angka terakhir lagi untuk memeriksa (relay tidak menghitung).
      if (!_disposed) _set(before);
      return PinResult.offline;
    }
  }

  /// Hasil aksi di HP co-host (layar memanggil ini dengan `CommitResult` mutator): `needPin` = sesi tab habis (sesi
  /// ke-5 atau lewat 24 jam) → entri dihapus, layar PIN. Status sync tidak berubah.
  void onCommit(CommitResult result) {
    if (result is CommitNeedPin) _needPin();
  }

  void _needPin() {
    _session = null;
    _tab.clear(_link.code);
    _set(
      CoHostSessionState(
        CoHostPhase.pin,
        tournamentName: ref.read(tournamentProvider)?.config.name ?? state.tournamentName,
      ),
    );
  }

  /// Keluar & mulai baru (19.3 langkah 13, AC-CH22): R15 → `200` atau sudah tidak aktif → hapus entri → Beranda app
  /// biasa (simpanan HP ini tidak pernah disentuh). Tidak ada tulisan turnamen.
  Future<LeaveResult> leave() async {
    final link = _link;
    final session = _session;
    if (session == null) return _left();
    try {
      final r = await _relay.leave(link.code, '${link.token}.$session').timeout(SharedSyncController.timeout);
      if (_disposed) return LeaveResult.offline;
      switch (r) {
        // 403 (dicabut / link mati / bukan co-host lagi) dan 404 (live sudah tidak ada) = slot memang sudah lepas.
        case LiveOk() ||
            LiveRefused(reason: LiveRefusal.revoked || LiveRefusal.dead || LiveRefusal.forbidden || LiveRefusal.gone):
          return _left();
        case LiveRefused(reason: LiveRefusal.needPin):
          _needPin();
          return LeaveResult.needPin;
        case _:
          return LeaveResult.offline;
      }
    } catch (_) {
      return LeaveResult.offline;
    }
  }

  LeaveResult _left() {
    _tab.clear(_link.code);
    ref.read(openHomeProvider)();
    return LeaveResult.left;
  }
}

final coHostSessionProvider = NotifierProvider<CoHostSession, CoHostSessionState>(CoHostSession.new);

/// Pelapor bendera di app biasa (22.7, 19P): co-host yang membuka "Buka Match Addict" di tab yang sama tanpa melepas
/// slot. Tab yang punya entri `mabar.cohost.*` mengirim R14 `{app, active}` saat mulai dan tiap kali "punya turnamen
/// berjalan" berubah; tanpa entri tidak ada permintaan (AC-CH1).
class CoHostFlagReporter extends Notifier<void> {
  bool _disposed = false;

  @override
  void build() {
    ref.onDispose(() => _disposed = true);
    ref.listen(tournamentProvider.select(_running), (prev, next) {
      if (prev != next) unawaited(_report(next));
    });
    final running = _running(ref.read(tournamentProvider));
    Future.microtask(() => _report(running));
  }

  static bool _running(ActiveTournament? a) => a != null && !a.tournament.isFinished;

  Future<void> _report(bool active) async {
    if (_disposed) return;
    final tab = ref.read(tabSessionProvider);
    final entries = tab.entries();
    if (entries.isEmpty) return;
    final relay = ref.read(liveRelayProvider);
    final app = ref.read(appVersionProvider);
    for (final e in entries) {
      try {
        final r = await relay
            .hello(e.code, '${e.t}.${e.s}', app: app, active: active)
            .timeout(SharedSyncController.timeout);
        // 401/403/404: sesi/slot/live tidak berlaku lagi → entri dihapus (tidak dilaporkan lagi).
        if (r case LiveRefused(
          reason: LiveRefusal.needPin ||
              LiveRefusal.revoked ||
              LiveRefusal.dead ||
              LiveRefusal.forbidden ||
              LiveRefusal.gone,
        )) {
          tab.clear(e.code);
        }
      } on LiveRelayException catch (x) {
        if (x.status == 401 || x.status == 403 || x.status == 404) tab.clear(e.code);
      } catch (_) {
        // Jaringan: dicoba lagi pada perubahan berikutnya; bendera basi tertangkap di klaim (19.13).
      }
    }
  }
}

final coHostFlagReporterProvider = NotifierProvider<CoHostFlagReporter, void>(CoHostFlagReporter.new);
