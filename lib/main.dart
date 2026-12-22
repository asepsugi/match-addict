import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/router/app_router.dart';
import 'core/router/browser_back.dart';
import 'core/theme/mabar_theme.dart';
import 'features/live/co_host_mode.dart';
import 'features/live/co_host_session.dart';
import 'features/live/handover.dart';
import 'features/live/host_link_notice.dart';
import 'features/live/live_host_controller.dart';
import 'features/live/live_screen.dart';
import 'features/live/live_view_controller.dart';
import 'features/live/open_home.dart';
import 'features/live/persist_storage.dart';
import 'features/live/shared_sync.dart';
import 'features/schedule/tournament_controller.dart';
import 'services/live/live_relay.dart';
import 'services/storage/co_host_store.dart';
import 'services/storage/tournament_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Tanggal di kartu hasil ditulis dalam bahasa Indonesia.
  initializeDateFormatting('id');

  // Seluruh layout mockup disusun untuk portrait; landscape tidak pernah didesain.
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);

  SystemChrome.setSystemUIOverlayStyle(MabarTheme.statusBarDark);

  // Dibuka dari link live (`#/live/KODE`): seluruh app jadi halaman penonton. Turnamen datang dari relay dan
  // simpanan Hive penonton sendiri tidak dibuka, jadi turnamennya di HP ini tidak pernah tertimpa.
  // Link co-host (`#/co/KODE-T`, logic.md 22.7) dibaca lebih dulu.
  // Link pindah sesi host `#/host/KODE-H` ("Buka di browser", 22.8b) dibaca paling dulu: selesai → alamat tanpa fragment.
  final hostLink = LiveRelay.hostIn(Uri.base);
  if (hostLink != null) return _bootHostLink(hostLink);
  // Penanda dibaca (dan dihapus) tiap boot biasa: toast 24bf sekali saja.
  final hostLinkNotice = takeHostLinkNotice();
  final coHostLink = LiveRelay.coHostIn(Uri.base);
  final liveCode = coHostLink == null ? LiveRelay.codeIn(Uri.base) : null;
  handleBrowserBack(appRouter);
  runApp(
    ProviderScope(
      overrides: liveCode == null
          ? [...await _ownOverrides(coHostLink), if (hostLinkNotice) hostLinkNoticeProvider.overrideWithValue(true)]
          : [
              liveCodeProvider.overrideWithValue(liveCode),
              tournamentProvider.overrideWith(LiveTournamentController.new),
            ],
      child: const MabarApp(),
    ),
  );
}

/// App biasa, atau mode co-host kalau ada [coHostLink] dan HP ini bukan host live itu (U-CH25). Mode co-host memasang
/// [CoHostStore] baca saja sebelum sync mulai: simpanan HP ini tidak dimuat sebagai turnamen/sesi live dan tidak ditulis.
Future<List<Override>> _ownOverrides(({String code, String token})? coHostLink) async {
  final box = await _openBox();
  final boot = await _finishInterruptedClaim(box == null ? TournamentStore.memory() : TournamentStore(box));
  final store = boot.store;
  // Klaim tertunda: baca saja sampai GET memutuskan (`docs/data.md` → Klaim tertunda).
  final pending = [if (boot.pending != null) pendingClaimStoreProvider.overrideWithValue(boot.pending)];
  if (coHostLink == null || hostsLive(store, coHostLink.code)) {
    return [tournamentStoreProvider.overrideWithValue(store), ...pending];
  }
  return [...coHostModeOverrides(coHostLink, CoHostStore(box)), ...pending];
}

/// Kait boot klaim serah (logic.md 22.8a langkah 6): `claimUndo` ada → selesaikan dulu sebelum layar pertama, di alamat
/// biasa maupun link co-host; `hostsLive` dicek sesudahnya. Klaim yang belum bisa diputuskan (tanpa internet) →
/// salinan memori keadaan sebelum klaim (baca saja), Hive tidak disentuh; [ClaimPendingWatcher] mengulang GET.
Future<({TournamentStore store, TournamentStore? pending})> _finishInterruptedClaim(TournamentStore store) =>
    finishInterruptedClaim(store, LiveRelay());

/// 22.8b: klaim terputus diselesaikan dulu (22.8a langkah 6), lalu [takeHostLink]. Selain tanpa internet halaman pindah
/// ke alamat biasa (`location.replace`, link hilang dari riwayat) dan boot ulang dari Hive. Tanpa internet: status
/// "Tidak ada internet", link tetap di address bar sampai dicoba ulang.
Future<void> _bootHostLink(({String code, String token}) link) async {
  final box = await _openBox();
  void offline() =>
      runApp(MaterialApp(debugShowCheckedModeBanner: false, theme: MabarTheme.light(), home: const HostLinkOffline()));
  TournamentStore? hive;
  if (box != null) {
    final boot = await _finishInterruptedClaim(TournamentStore(box));
    // Klaim lama tertunda (review L-1): link tetap di address bar, tidak pindah ke Beranda, relay tidak dihubungi.
    if (boot.pending != null) return offline();
    hive = boot.store;
  }
  final result = await takeHostLink(hive, LiveRelay(), link);
  if (result == HostLinkBoot.offline) return offline();
  if (result == HostLinkBoot.moved) await persistStorage();
  // 24bf: turnamen lain berjalan → toast di Beranda setelah pindah alamat (penanda sessionStorage, tanpa kode/token).
  if (result == HostLinkBoot.running) markHostLinkNotice();
  openHome();
}

/// Box Hive untuk turnamen. Kalau gagal dibuka (disk penuh, browser mode
/// private), app tetap jalan dengan penyimpanan memori (null) — lebih baik kehilangan
/// resume daripada gagal start.
Future<Box<String>?> _openBox() async {
  try {
    await Hive.initFlutter();
    return await Hive.openBox<String>(TournamentStore.boxName);
  } catch (_) {
    return null;
  }
}

class MabarApp extends ConsumerWidget {
  const MabarApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Live score host hidup sepanjang app: skor dari layar mana pun, dan resume dari Beranda, ikut terkirim.
    ref.listen(liveHostProvider, (_, __) {});
    // Klaim serah tertunda saat boot: GET diulang sampai diputuskan, lalu boot ulang (diam kalau tidak tertunda).
    ref.listen(claimPendingWatcherProvider, (_, __) {});
    if (ref.read(coHostLinkProvider) != null) {
      // Mode co-host: sesi + sync (satu-satunya pengambil) hidup sepanjang app.
      ref.listen(sharedSyncProvider, (_, __) {});
      ref.listen(coHostSessionProvider, (_, __) {});
    } else if (ref.read(liveCodeProvider) == null) {
      // App biasa di tab yang pernah jadi co-host: laporkan bendera turnamen berjalan (19P); tanpa entri diam.
      ref.listen(coHostFlagReporterProvider, (_, __) {});
    }
    return MaterialApp.router(
      title: 'Match Addict',
      debugShowCheckedModeBanner: false,
      theme: MabarTheme.light(),
      routerConfig: appRouterConfig,
      // Default untuk semua layar. Beranda memasang region putih sendiri; tanpa
      // default ini gaya putihnya terbawa ke layar berikutnya (Flutter hanya
      // mengganti gaya status bar kalau menemukan region lain).
      // Fondasi → Skala teks HP: teks mengikuti ukuran font HP sampai 1,3, di atas itu tetap 1,3 (keputusan 120).
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: AnnotatedRegion<SystemUiOverlayStyle>(value: MabarTheme.statusBarDark, child: child!),
      ),
    );
  }
}
