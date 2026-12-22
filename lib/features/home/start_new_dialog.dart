import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/theme/mabar_theme.dart';
import '../../core/widgets/mabar_ball.dart';
import '../../core/widgets/mabar_controls.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../services/live/co_host.dart';
import '../live/handover.dart';

/// Dialog "Mulai turnamen baru?" (01h) untuk HP host yang punya co-host (24o, 24aw–24az). Mengembalikan true = lanjut
/// membuat turnamen baru (sudah diserahkan, atau tanpa host baru), false = batal.
///
/// [rows] = `HandoverController.rows()`: null = tidak ada co-host (dialog 01h apa adanya), kosong = ada co-host tapi tidak
/// ada yang bisa ditunjuk atau HP ini offline (24o), selain itu daftar "Serahkan ke". [turnamen] = baris nama + round;
/// [archived] = turnamen di slot terakhir (19O, keputusan 177): tanpa round, tombol "Mulai baru", tidak ada yang dihapus.
Future<bool> showStartNewDialog(
  BuildContext context, {
  required String turnamen,
  required bool archived,
  required List<HandoverRow>? rows,
}) async {
  final confirmLabel = archived ? 'Mulai baru' : 'Hapus & mulai baru';
  if (rows == null || rows.isEmpty) {
    final revoke = rows != null ? '\nCo-host ikut dicabut.' : '';
    return showMabarConfirm(
      context,
      title: 'Mulai turnamen baru?',
      message: archived ? 'Co-host ikut dicabut.' : 'Turnamen yang berjalan akan dihapus:\n$turnamen$revoke',
      confirmLabel: confirmLabel,
      destructive: !archived,
    );
  }
  final result = await showDialog<bool>(
    context: context,
    useSafeArea: false,
    barrierDismissible: false,
    builder: (_) => _HandoverDialog(turnamen: turnamen, archived: archived, rows: rows, confirmLabel: confirmLabel),
  );
  return result ?? false;
}

/// Teks toast serah gagal (24az); null = tidak ada toast ([HandoverResult.handedOver], [HandoverResult.busy]).
({String text, IconData icon})? handoverFailure(HandoverResult result, int slot) => switch (result) {
  HandoverResult.handedOver || HandoverResult.busy => null,
  HandoverResult.active => (text: 'Co-host $slot punya turnamen aktif · belum diserahkan', icon: MabarIcons.info),
  HandoverResult.invalid => (text: 'Co-host $slot tidak bisa menerima · belum diserahkan', icon: MabarIcons.info),
  HandoverResult.notConnected => (text: 'Co-host $slot tidak terhubung · belum diserahkan', icon: MabarIcons.info),
  HandoverResult.offline => (text: 'Tidak ada internet · belum diserahkan', icon: MabarIcons.wifiSlash),
  HandoverResult.stale || HandoverResult.gone => (text: 'Data diperbarui · ulangi', icon: MabarIcons.arrowClockwise),
};

class _HandoverDialog extends ConsumerStatefulWidget {
  final String turnamen;
  final bool archived;
  final List<HandoverRow> rows;
  final String confirmLabel;

  const _HandoverDialog({
    required this.turnamen,
    required this.archived,
    required this.rows,
    required this.confirmLabel,
  });

  @override
  ConsumerState<_HandoverDialog> createState() => _HandoverDialogState();
}

class _HandoverDialogState extends ConsumerState<_HandoverDialog> {
  late List<HandoverRow> _rows = widget.rows;

  /// Dialog selalu terbuka tanpa pilihan (keputusan 176); ketuk baris terpilih sekali lagi = lepas.
  int? _selected;
  bool _busy = false;

  Future<void> _confirm() async {
    final slot = _selected;
    if (slot == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _busy = true);
    final controller = ref.read(handoverProvider.notifier);
    final result = await controller.handOver(slot);
    if (!mounted) return;
    if (result == HandoverResult.handedOver) {
      Navigator.of(context).pop(true);
      return;
    }
    final failure = handoverFailure(result, slot);
    if (failure != null) showMabarToast(context, failure.text, icon: failure.icon);
    // Dialog basi (stale/gone): baris dari amplop terbaru; pilihan yang tidak bisa dipilih lagi dilepas.
    final fresh = controller.rows();
    setState(() {
      _busy = false;
      if (fresh != null) _rows = fresh;
      if (!_rows.any((r) => r.slot == _selected && r.enabled)) _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Mulai turnamen baru?', style: MabarType.dialogTitle.copyWith(color: MabarColors.ink)),
              const SizedBox(height: 8),
              Text(widget.turnamen, style: _body),
              // `.dialog .glabel { margin: 6px 0 -2px }` di antara gap 8.
              const SizedBox(height: 8 + 6),
              Text('Serahkan ke', style: MabarType.label),
              const SizedBox(height: 8 - 2 + 2),
              for (var i = 0; i < _rows.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                MabarOption(
                  minHeight: 52,
                  label: 'Co-host ${_rows[i].slot}',
                  sublabel: _rows[i].disabledReason,
                  selected: _selected == _rows[i].slot,
                  enabled: _rows[i].enabled && !_busy,
                  onTap: () => setState(() => _selected = _selected == _rows[i].slot ? null : _rows[i].slot),
                ),
              ],
              const SizedBox(height: 8 + 2),
              Text(
                widget.archived
                    ? 'Tanpa host baru: co-host dicabut.'
                    : 'Tanpa host baru: turnamen dihapus, co-host dicabut.',
                style: _body,
              ),
              const SizedBox(height: 8 + 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (_busy)
                    const _Handing()
                  else ...[
                    MabarTextButton(
                      label: 'Batal',
                      tone: MabarTextTone.neutral,
                      onPressed: () => Navigator.of(context).pop(false),
                    ),
                    const SizedBox(width: 4),
                    MabarTextButton(
                      label: widget.confirmLabel,
                      tone: widget.archived ? MabarTextTone.court : MabarTextTone.danger,
                      onPressed: _confirm,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static final _body = MabarType.body.copyWith(fontSize: 15, height: 1.5, color: MabarColors.ink2);
}

/// "Menyerahkan…" dengan bola berputar (24ay): tombol clay mati, tanpa Batal.
class _Handing extends StatelessWidget {
  const _Handing();

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: 'Menyerahkan',
    excludeSemantics: true,
    child: SizedBox(
      height: MabarSize.iconButton,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MabarSpinningBall(size: MabarSize.iconInButton),
            const SizedBox(width: 6),
            Text('Menyerahkan…', style: MabarType.textButton.copyWith(color: MabarColors.clay)),
          ],
        ),
      ),
    ),
  );
}
