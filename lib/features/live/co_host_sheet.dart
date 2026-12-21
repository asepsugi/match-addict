import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/theme/mabar_theme.dart';
import '../../core/widgets/mabar_controls.dart';
import '../../core/widgets/mabar_group.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../core/widgets/qr_code.dart';
import '../../models/models.dart';
import '../../services/live/co_host.dart';
import '../schedule/tournament_controller.dart';
import 'capabilities.dart';
import 'co_host_session.dart';
import 'live_host_controller.dart';
import 'shared_sync.dart';

/// Batas co-host (keputusan 166); slot link mati ikut dihitung.
const coHostLimit = 2;

/// Item "Co-host" menu ⋯ (24a, 24h), tepat di bawah "Live score". Null = tidak tampil: HP co-host (C10), atau turnamen
/// diakhiri tanpa co-host (U-CH17: setelah diakhiri tetap ada selama slot terisi, termasuk link mati).
MabarMenuItem<T>? coHostMenuItem<T>(WidgetRef ref, T value) {
  if (!ref.read(capabilitiesProvider).can(CoHostAction.invite)) return null;
  final slots = ref.read(liveSessionProvider)?.coHosts.length ?? 0;
  if (_ended(ref.read(tournamentProvider)) && slots == 0) return null;
  return MabarMenuItem(
    icon: MabarIcons.deviceMobile,
    label: 'Co-host',
    value: value,
    meta: slots == 0 ? null : '$slots/$coHostLimit',
  );
}

bool _ended(ActiveTournament? t) => t == null || t.tournament.isFinished;

/// Dari menu ⋯ atau tag "n co-host": belum ada co-host → dialog undang (24b/24c); sudah ada → sheet Co-host (24i/24j,
/// 24ap, 24ar).
Future<void> showCoHostSheet(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(capabilitiesProvider).can(CoHostAction.invite)) return;
  if (container.read(liveSessionProvider)?.coHosts.isNotEmpty ?? false) {
    await showMabarSheetRoute<void>(context, builder: (_) => const CoHostSheet());
  } else if (!_ended(container.read(tournamentProvider))) {
    await _invite(context);
  }
}

/// 19 pt di atas footer sheet, seperti toast di sheet Live score.
double _sheetToastBottom(BuildContext context) =>
    MabarSize.primaryButton + max(16.0, MediaQuery.paddingOf(context).bottom) + 19;

/// Dialog ya/tidak yang tetap terbuka dan modal selama [run] berjalan (hasilnya datang dari relay): kedua tombol mati,
/// back dan scrim tidak menutup. Hasil null = Batal.
class _BusyConfirm<T> extends StatefulWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final bool destructive;
  final Future<T> Function() run;

  const _BusyConfirm({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.destructive,
    required this.run,
  });

  @override
  State<_BusyConfirm<T>> createState() => _BusyConfirmState<T>();
}

class _BusyConfirmState<T> extends State<_BusyConfirm<T>> {
  bool _busy = false;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await widget.run();
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: MabarConfirmDialog(
      title: widget.title,
      message: widget.message,
      confirmLabel: widget.confirmLabel,
      destructive: widget.destructive,
      busy: _busy,
      onCancel: () => Navigator.of(context).pop(),
      onConfirm: _confirm,
    ),
  );
}

Future<T?> _showBusyConfirm<T>(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
  required Future<T> Function() run,
}) => showDialog<T>(
  context: context,
  useSafeArea: false,
  barrierDismissible: false,
  builder: (_) =>
      _BusyConfirm<T>(title: title, message: message, confirmLabel: confirmLabel, destructive: destructive, run: run),
);

/// Keluar & mulai baru di HP co-host (24at, 24au): dialog tetap terbuka selama relay belum menjawab. Berhasil → sesi
/// melepas slot dan membuka Beranda sendiri; tanpa internet → toast, tetap co-host. "Keluar" biru: turnamen host tidak
/// berubah.
Future<void> confirmLeaveCoHost(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final result = await _showBusyConfirm<LeaveResult>(
    context,
    title: 'Keluar dari turnamen ini?',
    message: 'Turnamen host tidak berubah.',
    confirmLabel: 'Keluar',
    run: () => container.read(coHostSessionProvider.notifier).leave(),
  );
  if (result == LeaveResult.offline && context.mounted) {
    showMabarToast(context, 'Tidak ada internet · belum keluar', icon: MabarIcons.wifiSlash);
  }
}

/// Dialog Undang (24b live belum menyala, 24c sudah) → sheet undangan (24f); gagal → toast 24d/24e, tidak ada yang
/// berubah. Dialog menunggu hasil relay dan tidak bisa ditutup selama itu.
Future<void> _invite(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  const risk = 'Siapa pun yang punya link dan PIN co-host bisa mengubah turnamen ini.';
  final liveOn = container.read(liveHostProvider) != null;
  final result = await _showBusyConfirm<CoHostInviteResult>(
    context,
    title: 'Undang co-host?',
    message: liveOn ? risk : 'Live score ikut menyala. $risk',
    confirmLabel: 'Undang',
    run: () => container.read(liveHostProvider.notifier).inviteCoHost(),
  );
  if (result == null || !context.mounted) return;
  switch (result.status) {
    case CoHostInviteStatus.invited:
      await showMabarSheetRoute<void>(context, builder: (_) => CoHostInviteSheet(result: result));
    case CoHostInviteStatus.offline:
      showMabarToast(context, 'Tidak ada internet · co-host belum diundang', icon: MabarIcons.wifiSlash);
    case CoHostInviteStatus.tooLarge:
      showMabarToast(context, 'Data terlalu besar · co-host belum diundang', icon: MabarIcons.info);
    case CoHostInviteStatus.failed:
      showMabarToast(context, 'Data diperbarui · ulangi', icon: MabarIcons.arrowClockwise);
  }
}

/// Sheet undangan (24f): QR (isi = link co-host), PIN besar di bawahnya, baris link, Bagikan link. PIN hanya tampil di
/// sini (keputusan 171) dan tidak ikut teks Bagikan.
class CoHostInviteSheet extends StatelessWidget {
  final CoHostInviteResult result;
  const CoHostInviteSheet({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final link = result.link ?? '';
    final pin = result.invite?.pin ?? '';
    return MabarSheet(
      title: 'Co-host ${result.invite?.slot ?? ''}'.trim(),
      footer: MabarButton(label: 'Bagikan link', icon: MabarIcons.shareNetwork, onPressed: () => _share(context, link)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: MabarQrCode(data: link)),
          const SizedBox(height: 16),
          // `.pincode`: label 15/700 di kiri angka 44, sebaris di tengah.
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                'PIN',
                style: MabarType.body.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: MabarColors.ink3),
              ),
              const SizedBox(width: 12),
              Semantics(
                label: 'PIN $pin',
                excludeSemantics: true,
                child: Text(
                  pin,
                  style: MabarType.numM.copyWith(
                    fontSize: 44,
                    height: 1,
                    letterSpacing: 44 * .08,
                    color: MabarColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          MabarGroup(
            color: MabarColors.paper,
            children: [
              MabarRow(
                padded: true,
                leading: const MabarRowIcon(MabarIcons.link),
                // `.url`: tanpa skema, pindah baris sebelum "#/co/" (<wbr> di frame).
                titleWidget: Text(
                  link.replaceFirst('https://', '').replaceFirst('#', '\n#'),
                  style: MabarType.body.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 22.4 / 15),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Hanya link, tanpa PIN (AC-CH20); share gagal → link disalin + toast "Link disalin" (pola 12c).
  Future<void> _share(BuildContext context, String link) async {
    try {
      await Share.share(link);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: link));
      if (context.mounted) showMabarToast(context, 'Link disalin', bottom: _sheetToastBottom(context));
    }
  }
}

/// Sheet Co-host (24i, 24j, 24ap, 24ar): satu baris per slot terisi (link mati dengan subjudul), Cabut per baris, Cabut
/// semua, Undang co-host (tanpa tombol setelah diakhiri, U-CH17). Tertutup sendiri kalau slot habis.
class CoHostSheet extends ConsumerWidget {
  const CoHostSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(liveSessionProvider, (_, next) {
      if (next == null || next.coHosts.isEmpty) {
        if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.of(context).pop();
      }
    });
    final slots = ref.watch(liveSessionProvider)?.coHosts ?? const [];
    final ended = _ended(ref.watch(tournamentProvider));
    final full = slots.length >= coHostLimit;
    return MabarSheet(
      title: 'Co-host',
      action: MabarTextButton(
        label: 'Cabut semua',
        tone: MabarTextTone.danger,
        onPressed: () => _revokeAll(context, ref),
      ),
      footer: ended
          ? null
          : full
          ? const MabarButton(label: 'Undang co-host', meta: '· maks $coHostLimit', variant: MabarButtonVariant.wait)
          : MabarButton(label: 'Undang co-host', icon: MabarIcons.plus, onPressed: () => _invite(context)),
      child: MabarGroup(
        color: MabarColors.paper,
        children: [
          for (final c in slots)
            MabarRow(
              leading: const MabarRowIcon(MabarIcons.deviceMobile),
              title: 'Co-host ${c.slot}',
              subtitle: c.dead ? 'Link mati · PIN salah 5 kali' : null,
              // `margin-right: -10px`: tombol 44 pt menjorok ke tepi kanan baris.
              trailing: Transform.translate(
                offset: const Offset(10, 0),
                child: MabarTextButton(
                  label: 'Cabut',
                  tone: MabarTextTone.danger,
                  onPressed: () => _revokeOne(context, ref, c.slot),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Cabut satu (24k) butuh internet: gagal → dialog dan sheet tertutup, toast 24m, co-host tetap.
  Future<void> _revokeOne(BuildContext context, WidgetRef ref, int slot) async {
    final status = await _showBusyConfirm<CoHostRevokeStatus>(
      context,
      title: 'Cabut Co-host $slot?',
      message: 'HP itu hanya bisa melihat.',
      confirmLabel: 'Cabut',
      destructive: true,
      run: () => ref.read(liveHostProvider.notifier).revokeCoHost(slot),
    );
    if (status != null && context.mounted) _afterRevoke(context, status);
  }

  /// Cabut semua: online → R11 (24l); tanpa internet → langsung mode sendiri, relay menyusul saat online (24ae, C9).
  Future<void> _revokeAll(BuildContext context, WidgetRef ref) async {
    final offline = ref.read(sharedSyncViewProvider)?.offline ?? false;
    final controller = ref.read(liveHostProvider.notifier);
    final status = await _showBusyConfirm<CoHostRevokeStatus>(
      context,
      title: 'Cabut semua co-host?',
      message: offline
          ? 'Perubahan dari HP lain yang belum masuk ke HP ini tidak dipakai.'
          : 'HP lain hanya bisa melihat.',
      confirmLabel: 'Cabut',
      destructive: true,
      run: () async {
        if (!offline) return controller.revokeAllCoHosts();
        controller.revokeAllOffline();
        return CoHostRevokeStatus.done;
      },
    );
    if (status != null && context.mounted) _afterRevoke(context, status);
  }

  void _afterRevoke(BuildContext context, CoHostRevokeStatus status) {
    switch (status) {
      case CoHostRevokeStatus.done:
        break; // sheet mengikuti daftar slot; kosong → tertutup sendiri
      case CoHostRevokeStatus.offline:
        Navigator.of(context).pop();
        showMabarToast(context, 'Tidak ada internet · co-host belum dicabut', icon: MabarIcons.wifiSlash);
      case CoHostRevokeStatus.failed:
        Navigator.of(context).pop();
        showMabarToast(context, 'Data diperbarui · ulangi', icon: MabarIcons.arrowClockwise);
    }
  }
}
