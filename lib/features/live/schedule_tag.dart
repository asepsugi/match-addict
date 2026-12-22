import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/time_text.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../services/live/in_app_browser.dart';
import '../../services/live/live_relay.dart';
import '../schedule/tournament_controller.dart';
import 'capabilities.dart';
import 'co_host_mode.dart';
import 'co_host_session.dart';
import 'co_host_sheet.dart';
import 'handover.dart';
import 'live_host_controller.dart';
import 'live_score.dart';
import 'live_view_controller.dart';
import 'open_external.dart';
import 'shared_sync.dart';

/// Jumlah slot co-host HP host (termasuk link mati, seperti "1/2" di menu). 0 = mode sendiri, tanpa tag.
final coHostCountProvider = Provider<int>(
  (ref) => ref.watch(liveSessionProvider.select((s) => s?.coHosts.length ?? 0)),
);

/// Tag di app bar Jadwal per peran (CH-9): penonton "Live", HP host "n co-host" (24g), HP co-host "Co-host" (24p),
/// "Offline · jam" di mode bersama (24ac, 24ad), dan "Versi app beda · host v…" (24ai). Tanpa co-host tidak ada tag
/// di HP host (persis 3.10). [hideLive] = penonton turnamen yang sudah final tidak diberi tag.
class ScheduleTag extends ConsumerWidget {
  final bool hideLive;
  const ScheduleTag({super.key, this.hideLive = false});

  static String _offline(DateTime? lastOk) => lastOk == null ? 'Offline' : 'Offline · ${clockText(lastOk)}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Penonton biasa (halaman `#/live/`): tag lama.
    if (ref.watch(liveCodeProvider) != null) return hideLive ? const SizedBox.shrink() : const LiveTag();
    final view = ref.watch(sharedSyncViewProvider);
    final offline = view?.offline ?? false;
    final onCoHostPage = ref.watch(coHostLinkProvider) != null && !ref.watch(coHostPromotedProvider);
    if (onCoHostPage) {
      if (view?.status == SyncStatus.versionMismatch) {
        final host = view?.hostApp;
        final text = host == null ? 'Versi app beda' : 'Versi app beda · host v${host.replaceFirst('v', '')}';
        return LiveTagChip(text: text, offline: true);
      }
      return switch (ref.watch(capabilitiesProvider.select((c) => c.role))) {
        AppRole.coHost => LiveTagChip(text: offline ? _offline(view?.lastOk) : 'Co-host', offline: offline),
        _ =>
          hideLive
              ? const SizedBox.shrink()
              : LiveTagChip(text: offline ? _offline(view?.lastOk) : 'Live', offline: offline),
      };
    }
    final count = ref.watch(coHostCountProvider);
    if (count == 0) return const SizedBox.shrink();
    return LiveTagChip(
      text: offline ? _offline(view?.lastOk) : '$count co-host',
      offline: offline,
      onTap: () => showCoHostSheet(context),
    );
  }
}

/// Toast alasan HP co-host jadi halaman penonton (24ag, 24ao): dicabut, atau PIN salah 5 kali.
final coHostNoticeTextProvider = Provider<String?>((ref) {
  final link = ref.watch(coHostLinkProvider);
  if (link == null || ref.watch(coHostPromotedProvider)) return null;
  final notice = ref.watch(coHostSessionProvider.select((s) => s.notice));
  final status = ref.watch(sharedSyncViewProvider.select((v) => v?.status));
  if (notice == CoHostNotice.dead || status == SyncStatus.dead) return 'PIN salah 5 kali · link mati';
  if (notice == CoHostNotice.revoked || status == SyncStatus.revoked) return 'Akses co-host dicabut';
  return null;
});

/// Browser tempat halaman ini dibuka (22.8b); di-override test.
final inAppBrowserProvider = Provider<InAppBrowser>((ref) => InAppBrowser.of(userAgent()));

/// Membuka alamat `intent://…` di browser luar; di-override test.
final openExternalProvider = Provider<void Function(String url)>((ref) => openExternal);

/// "Buka di browser" tampil (keputusan 178 (3), 179): tab ini jadi host lewat klaim serah, turnamen hasil serah sedang
/// dibuka, dan browser dalam-app ini terbukti bisa membuka browser luar (keputusan 180: Instagram Android, CH-17).
final openInBrowserProvider = Provider<bool>((ref) {
  if (!ref.watch(inAppBrowserProvider).canOpenExternal) return false;
  // Penanda tersimpan di sesi live (keputusan 182), bukan `coHostPromotedProvider` yang hilang saat dimuat ulang.
  final s = ref.watch(liveSessionProvider);
  return s != null &&
      s.promoted &&
      !s.claim &&
      ref.watch(tournamentProvider.select((a) => a?.tournament.id)) == s.tournamentId;
});

/// Link `#/host/KODE-H` dibuat di sini saat tombol diketuk dan langsung diserahkan ke OS, tidak pernah ditampilkan
/// (jebakan 22.13 #34). Sesi WebView ini tidak dilepas.
void openInBrowser(ProviderContainer container) {
  final s = container.read(liveSessionProvider);
  if (s == null || s.claim) return;
  final url = container.read(inAppBrowserProvider).externalLink(LiveRelay.hostLink(s.code, s.token));
  if (url != null) container.read(openExternalProvider)(url);
}

/// Menampilkan [coHostNoticeTextProvider] sekali tiap kali nilainya berubah, juga saat halaman baru dibuka (link lama
/// dibuka lagi → toast yang sama, 24ag). Juga toast "Sekarang host turnamen ini" setelah klaim serah (24bb), dengan
/// "Buka di browser" di browser dalam-app (24be) yang muncul lagi tiap Jadwal dibuka (keputusan 179).
class CoHostNoticeToast extends ConsumerStatefulWidget {
  final Widget child;
  const CoHostNoticeToast({super.key, required this.child});

  @override
  ConsumerState<CoHostNoticeToast> createState() => _CoHostNoticeToastState();
}

class _CoHostNoticeToastState extends ConsumerState<CoHostNoticeToast> {
  /// Toast bertombol (8 detik) hilang saat Jadwal ditinggalkan (24be).
  VoidCallback? _dismissHost;

  @override
  void dispose() {
    _dismissHost?.call();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _show(ref.read(coHostNoticeTextProvider));
      if (mounted && ref.read(openInBrowserProvider)) _showHost();
    });
  }

  void _show(String? text) {
    if (text != null && mounted) showMabarToast(context, text, icon: MabarIcons.info);
  }

  void _showHost() {
    if (!mounted) return;
    // Container, bukan `ref`: toast bisa diketuk setelah Jadwal ini ditutup.
    final container = ProviderScope.containerOf(context, listen: false);
    _dismissHost?.call();
    _dismissHost = showMabarToast(
      context,
      'Sekarang host turnamen ini',
      action: ref.read(openInBrowserProvider)
          ? (label: 'Buka di browser', onTap: () => openInBrowser(container))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(coHostNoticeTextProvider, (prev, next) {
      if (next != prev) _show(next);
    });
    ref.listen(claimedNoticeProvider, (prev, next) {
      if (next > (prev ?? 0)) _showHost();
    });
    return widget.child;
  }
}
