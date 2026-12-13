import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/mabar_theme.dart';
import '../../models/models.dart';
import '../schedule/schedule_fixed_screen.dart';
import '../schedule/schedule_mixed_screen.dart';
import '../schedule/tournament_controller.dart';
import 'co_host_mode.dart';
import 'co_host_session.dart';
import 'live_host_controller.dart';
import 'live_screen.dart';
import 'shared_sync.dart';

/// Halaman co-host `#/co/KODE-T` (22.7) = [LiveScreen] + status co-host: memuat (12o), tidak ditemukan (12n), tidak bisa
/// dibuka, tanpa internet (12p), layar PIN (22.7a), lalu Jadwal Fixed/Mixed yang sama dengan host. Wewenang tombol di
/// Jadwal dari `capabilitiesProvider` (CH-9).
class CoHostScreen extends ConsumerWidget {
  const CoHostScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Link co-host di browser host live itu (U-CH25): `main()` sudah boot sebagai host, rute ini hanya meneruskan.
    if (ref.watch(coHostLinkProvider) == null) return const _HostRedirect();
    // Live hilang saat co-host membuka Klasemen/Detail: kembali ke sini untuk menampilkan pesannya (pola LiveScreen).
    ref.listen(sharedSyncViewProvider.select((v) => v?.status), (_, status) {
      if (status == SyncStatus.gone) Navigator.of(context).popUntil((route) => route.isFirst);
    });
    final session = ref.watch(coHostSessionProvider);
    final status = ref.watch(sharedSyncViewProvider.select((v) => v?.status));
    final active = ref.watch(tournamentProvider);
    return switch (session.phase) {
      CoHostPhase.loading => const LiveLoading(),
      CoHostPhase.gone => const LiveMessage('Live tidak ditemukan'),
      CoHostPhase.unreadable => const LiveMessage('Live tidak bisa dibuka'),
      CoHostPhase.noInternet => LiveNoInternet(
        retrying: session.busy,
        onRetry: () => unawaited(ref.read(coHostSessionProvider.notifier).retry()),
      ),
      CoHostPhase.pin => const _PinPending(),
      CoHostPhase.joined => switch (status) {
        SyncStatus.gone => const LiveMessage('Live tidak ditemukan'),
        SyncStatus.unreadable when active == null => const LiveMessage('Live tidak bisa dibuka'),
        _ when active == null => const LiveLoading(),
        _ =>
          active.config.mode == PartnerMode.fixed
              ? ScheduleFixedScreen(config: active.config)
              : ScheduleMixedScreen(config: active.config),
      },
    };
  }
}

/// Tempat layar PIN (CH-14, frame 24ak–24ao) yang memanggil `CoHostSession.submitPin`; sampai itu ada, halaman kosong.
class _PinPending extends StatelessWidget {
  const _PinPending();

  @override
  Widget build(BuildContext context) => const Scaffold(backgroundColor: MabarColors.paper);
}

/// U-CH25: rute awal Jadwal (turnamen live di slot aktif) atau Beranda (slot terakhir), tanpa layar PIN.
class _HostRedirect extends ConsumerStatefulWidget {
  const _HostRedirect();

  @override
  ConsumerState<_HostRedirect> createState() => _HostRedirectState();
}

class _HostRedirectState extends ConsumerState<_HostRedirect> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final active = ref.read(tournamentProvider);
      final live = ref.read(liveSessionProvider);
      active != null && active.tournament.id == live?.tournamentId
          ? context.go('/schedule', extra: active.config)
          : context.go('/');
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(backgroundColor: MabarColors.paper);
}
