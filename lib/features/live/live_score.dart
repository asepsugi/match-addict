import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/theme/mabar_theme.dart';
import '../../core/time_text.dart';
import '../../core/widgets/mabar_ball.dart';
import '../../core/widgets/mabar_controls.dart';
import '../../core/widgets/mabar_group.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../models/models.dart';
import '../../services/live/live_relay.dart';
import '../schedule/tournament_controller.dart';
import '../../services/live/co_host.dart';
import 'capabilities.dart';
import 'co_host_mode.dart';
import 'live_host_controller.dart';
import 'live_view_controller.dart';
import 'shared_sync.dart';

/// Data sheet Live score: HP host dari [LiveHost]; HP co-host dari link co-host (24r), jam = pengambilan terakhir yang
/// berhasil (co-host tidak menyimpan amplop terakhir).
typedef LiveScoreInfo = ({String code, DateTime? sentAt, bool waiting});

final liveScoreInfoProvider = Provider<LiveScoreInfo?>((ref) {
  final live = ref.watch(liveHostProvider);
  if (live != null) return (code: live.code, sentAt: live.sentAt, waiting: live.waiting);
  final link = ref.watch(coHostLinkProvider);
  if (link == null || ref.watch(coHostPromotedProvider)) return null;
  return (code: link.code, sentAt: ref.watch(sharedSyncViewProvider.select((v) => v?.lastOk)), waiting: false);
});

/// Item "Live score" menu ⋯ Jadwal (12a, 12f): titik bola kalau live menyala.
MabarMenuItem<T> liveScoreMenuItem<T>(WidgetRef ref, T value) => MabarMenuItem(
  icon: MabarIcons.broadcast,
  label: 'Live score',
  value: value,
  live: ref.read(liveScoreInfoProvider) != null,
);

/// Dari menu ⋯: belum live → dialog mulai (12b), gagal → toast (12g, 12s); sudah live → langsung sheet (12c).
Future<void> openLiveScore(BuildContext context, WidgetRef ref) async {
  // HP co-host tidak memulai live (hanya melihat dan membagikan link penonton, 24r).
  if (ref.read(liveHostProvider) == null && !ref.read(capabilitiesProvider).can(CoHostAction.invite)) {
    if (ref.read(liveScoreInfoProvider) != null) {
      await showMabarSheetRoute<void>(context, builder: (_) => const LiveScoreSheet());
    }
    return;
  }
  if (ref.read(liveHostProvider) == null) {
    final ok = await showMabarConfirm(
      context,
      title: 'Mulai live score?',
      message: 'Jadwal, skor, dan nama pemain bisa dilihat siapa saja yang punya link.',
      confirmLabel: 'Mulai',
    );
    if (!ok || !context.mounted) return;
    final result = await ref.read(liveHostProvider.notifier).start();
    if (result != LiveStartResult.started) {
      if (context.mounted) {
        // 12s: relay menolak karena data terlalu besar, bukan karena internet.
        if (result == LiveStartResult.tooLarge) {
          showMabarToast(context, 'Data terlalu besar · live belum dimulai', icon: MabarIcons.info);
        } else {
          showMabarToast(context, 'Tidak ada internet · live belum dimulai', icon: MabarIcons.wifiSlash);
        }
      }
      return;
    }
  }
  if (context.mounted) await showMabarSheetRoute<void>(context, builder: (_) => const LiveScoreSheet());
}

/// Sheet Live score (12c, 12d): link penonton, jam kiriman terakhir, Bagikan link, Hentikan (→ 12e).
class LiveScoreSheet extends ConsumerWidget {
  const LiveScoreSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveScoreInfoProvider);
    if (live == null) return const SizedBox.shrink();
    // Hentikan hanya di HP host (keputusan 169, 24r).
    final canStop = ref.watch(capabilitiesProvider).can(CoHostAction.stopLive);
    final sent = live.sentAt == null ? null : clockText(live.sentAt!);
    return MabarSheet(
      title: 'Live score',
      subtitle: live.waiting
          ? ['Menunggu internet', if (sent != null) 'terakhir terkirim $sent'].join(' · ')
          : 'Terkirim ${sent ?? ''}'.trim(),
      action: canStop
          ? MabarTextButton(label: 'Hentikan', tone: MabarTextTone.danger, onPressed: () => _stop(context, ref))
          : null,
      footer: MabarButton(
        label: 'Bagikan link',
        icon: MabarIcons.shareNetwork,
        onPressed: () => _share(context, ref, LiveRelay.link(live.code)),
      ),
      child: MabarGroup(
        children: [
          MabarRow(
            padded: true,
            leading: const MabarRowIcon(MabarIcons.link),
            // `.url` — jarak baris 22,4 (strut 16 × 1,4 baris anonim di frame, bukan 1,35 × 15) — tanpa skema, pindah baris sesudah "match-addict/" (<wbr> di frame) supaya kodenya tidak terpotong.
            titleWidget: Text(
              '${LiveRelay.viewerBase.replaceFirst('https://', '')}\n#/live/${live.code}',
              style: MabarType.body.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 22.4 / 15),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _stop(BuildContext context, WidgetRef ref) async {
    final ok = await showMabarConfirm(
      context,
      title: 'Hentikan live score?',
      // 24n: dengan co-host kalimat kedua (U-CH11); tanpa co-host persis 12e.
      message: ref.read(liveSessionProvider)?.coHosts.isNotEmpty ?? false
          ? 'Link tidak bisa dibuka lagi. Co-host ikut dicabut.'
          : 'Link tidak bisa dibuka lagi.',
      confirmLabel: 'Hentikan',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    if (await ref.read(liveHostProvider.notifier).stop()) {
      if (context.mounted) Navigator.of(context).pop();
    } else if (context.mounted) {
      showMabarToast(
        context,
        'Tidak ada internet · live belum dihentikan',
        icon: MabarIcons.wifiSlash,
        bottom: _toastBottom(context),
      );
    }
  }

  Future<void> _share(BuildContext context, WidgetRef ref, String link) async {
    final config = ref.read(tournamentProvider)?.config;
    final text = 'Live score ${config?.name ?? config?.sport.label ?? ''}'.trim();
    try {
      await Share.share('$text\n$link');
    } catch (_) {
      // Share sheet tidak tersedia (browser lama): link disalin, seperti Bagikan poster.
      await Clipboard.setData(ClipboardData(text: link));
      if (context.mounted) showMabarToast(context, 'Link disalin', bottom: _toastBottom(context));
    }
  }

  /// 19 pt di atas tombol Bagikan link, seperti toast di atas action bar.
  static double _toastBottom(BuildContext context) =>
      MabarSize.primaryButton + max(16.0, MediaQuery.paddingOf(context).bottom) + 19;
}

/// `.livetag` — pengganti ⋯ di Jadwal penonton: "Live" (12h) atau "Offline" abu (12m). Tidak tampil setelah Final.
class LiveTag extends ConsumerWidget {
  const LiveTag({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(liveViewProvider.select((v) => v?.status == LiveViewStatus.offline));
    final lastOk = ref.watch(liveViewProvider.select((v) => v?.lastOk));
    // "Offline · 19.48": jam cek terakhir yang berhasil, supaya penonton tahu seberapa basi datanya.
    final text = offline ? (lastOk == null ? 'Offline' : 'Offline · ${clockText(lastOk)}') : 'Live';
    return Semantics(liveRegion: true, label: text, excludeSemantics: true, child: _tag(offline, text));
  }

  Widget _tag(bool offline, String text) => LiveTagChip(text: text, offline: offline);
}

/// `.livetag` (30 pt): titik bola + teks. Dipakai tag "Live" penonton dan tag Co-host (24g, 24p, 24ac, 24ai); [onTap]
/// membuka sheet Co-host dan memberi area ketuk 48 pt tanpa mengubah tinggi tampilannya.
class LiveTagChip extends StatelessWidget {
  final String text;
  final bool offline;
  final VoidCallback? onTap;

  const LiveTagChip({super.key, required this.text, this.offline = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final chip = Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(color: MabarColors.card, borderRadius: BorderRadius.circular(15)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LiveDot(off: offline),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MabarType.body.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: offline ? MabarColors.ink3 : MabarColors.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return chip;
    return Semantics(
      button: true,
      label: text,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: chip),
      ),
    );
  }
}
