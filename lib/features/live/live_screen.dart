import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mabar_theme.dart';
import '../../core/widgets/mabar_ball.dart';
import '../../core/widgets/mabar_controls.dart';
import '../../models/models.dart';
import '../schedule/schedule_fixed_screen.dart';
import '../schedule/schedule_mixed_screen.dart';
import '../schedule/tournament_controller.dart';
import 'live_view_controller.dart';
import 'open_home.dart';

/// Halaman penonton `#/live/KODE` (12h–12o): Jadwal Fixed/Mixed yang sama dengan host dalam mode baca saja,
/// atau keadaan memuat / tidak ditemukan.
class LiveScreen extends ConsumerWidget {
  const LiveScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Live dihentikan saat penonton membuka Klasemen/Detail: layar itu kehilangan turnamennya, jadi kembali ke sini
    // untuk menampilkan pesannya.
    ref.listen(liveViewProvider.select((v) => v?.status), (_, status) {
      if (status == LiveViewStatus.gone || status == LiveViewStatus.unreadable) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    final status = ref.watch(liveViewProvider.select((v) => v?.status));
    final active = ref.watch(tournamentProvider);
    return switch (status) {
      null || LiveViewStatus.gone => const LiveMessage('Live tidak ditemukan'),
      LiveViewStatus.unreadable => const LiveMessage('Live tidak bisa dibuka'),
      LiveViewStatus.noInternet || LiveViewStatus.retrying => LiveNoInternet(
        retrying: status == LiveViewStatus.retrying,
        onRetry: () => unawaited(ref.read(liveViewProvider.notifier).retry()),
      ),
      _ when active == null => const LiveLoading(),
      _ =>
        active.config.mode == PartnerMode.fixed
            ? ScheduleFixedScreen(config: active.config)
            : ScheduleMixedScreen(config: active.config),
    };
  }
}

/// `.centermsg` — isi di tengah ruang di bawah app bar kosong, 80 pt lebih tinggi dari tengah layar.
class _Centered extends StatelessWidget {
  final Widget child;
  const _Centered({required this.child});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MabarColors.paper,
    body: Padding(
      // App bar tanpa judul: 7 pt di bawah safe area + padding bawah 12.
      padding: EdgeInsets.fromLTRB(32, MediaQuery.paddingOf(context).top + 19, 32, 80),
      child: Center(child: child),
    ),
  );
}

class LiveMessage extends StatelessWidget {
  final String title;
  const LiveMessage(this.title, {super.key});

  @override
  Widget build(BuildContext context) => _Centered(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: MabarType.sheetTitle.copyWith(color: MabarColors.ink, height: 1.15),
        ),
        const SizedBox(height: 14),
        const MabarButton(
          label: 'Buka Match Addict',
          variant: MabarButtonVariant.secondary,
          small: true,
          onPressed: openHome,
        ),
      ],
    ),
  );
}

/// 12p / 12r: pola 12n (judul tengah + satu tombol sekunder kecil). "Coba lagi" memanggil cek yang sama dengan cek
/// otomatis; saat mencoba tombol mati dan bola 18 berputar di kirinya. Judul `liveRegion` supaya dibacakan saat muncul.
/// Dipakai juga halaman co-host (22.7) dengan [onRetry] miliknya.
class LiveNoInternet extends StatelessWidget {
  final bool retrying;
  final VoidCallback onRetry;
  const LiveNoInternet({super.key, required this.retrying, required this.onRetry});

  @override
  Widget build(BuildContext context) => _Centered(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            'Tidak ada internet',
            textAlign: TextAlign.center,
            style: MabarType.sheetTitle.copyWith(color: MabarColors.ink, height: 1.15),
          ),
        ),
        const SizedBox(height: 14),
        Semantics(
          label: retrying ? 'Coba lagi, sedang mencoba' : null,
          button: retrying ? true : null,
          enabled: retrying ? false : null,
          excludeSemantics: retrying,
          child: MabarButton(
            label: 'Coba lagi',
            variant: MabarButtonVariant.secondary,
            small: true,
            leading: retrying ? const _SpinningBall(size: 18) : null,
            onPressed: retrying ? null : onRetry,
          ),
        ),
      ],
    ),
  );
}

/// 12o: bola wordmark berputar sampai pengecekan pertama kembali (diam kalau animasi dimatikan).
class LiveLoading extends StatelessWidget {
  const LiveLoading({super.key});

  @override
  Widget build(BuildContext context) => const _Centered(child: _SpinningBall(size: 40));
}

/// Bola wordmark berputar (12o, 12r); diam kalau animasi dimatikan.
class _SpinningBall extends StatefulWidget {
  final double size;
  const _SpinningBall({required this.size});

  @override
  State<_SpinningBall> createState() => _SpinningBallState();
}

class _SpinningBallState extends State<_SpinningBall> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    turns: _spin,
    child: MabarBall(size: widget.size),
  );
}
