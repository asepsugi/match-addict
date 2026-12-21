import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../services/live/co_host.dart';
import 'co_host_session.dart';

/// Akibat sebuah [CommitResult] bagi layar/sheet yang memanggil mutator (logic.md 22.4, 22.5.2; frame 24x/24y/24ab/
/// 24aj/24aa). `saved` = lanjut seperti biasa; `stay` = layar tetap terbuka dengan isian; `close` = layar/sheet tertutup.
enum CommitOutcome { saved, stay, close }

/// Toast yang menyertai hasil, atau null kalau tidak ada teks (invalid, busy, gone, versionMismatch, dicabut, PIN).
/// Host `gone` belum punya frame/teks: layar diam, isian tetap (keputusan review CH-5).
({String text, IconData icon})? commitNoticeOf(CommitResult result) => switch (result) {
  CommitOffline() => (text: 'Tidak ada internet · belum tersimpan', icon: MabarIcons.wifiSlash),
  CommitTooLarge() => (text: 'Data terlalu besar · belum tersimpan', icon: MabarIcons.info),
  CommitStale(:final outcome) => switch (outcome) {
    KeepOpen() => (text: 'Data diperbarui · simpan lagi', icon: MabarIcons.arrowClockwise),
    MatchChanged(:final label) => (text: '$label sudah diubah di HP lain', icon: MabarIcons.arrowClockwise),
    RoundExists(:final round) => (text: 'R$round sudah dibuat di HP lain', icon: MabarIcons.arrowClockwise),
    ConflictRetry() => (text: 'Data diperbarui · ulangi', icon: MabarIcons.arrowClockwise),
  },
  _ => null,
};

CommitOutcome commitOutcomeOf(CommitResult result) => switch (result) {
  CommitSaved() => CommitOutcome.saved,
  // Dicabut / link mati / PIN: layar yang terbuka tertutup, isian hilang (19.4 c, 22.2); halaman penonton atau layar
  // PIN diurus `CoHostScreen`.
  // `versionMismatch`: HP ini sudah penonton (22.7), isian tidak ada gunanya lagi (AC-CH16).
  CommitRevoked() || CommitDead() || CommitNeedPin() || CommitVersionMismatch() => CommitOutcome.close,
  CommitStale(:final outcome) => switch (outcome) {
    KeepOpen() => CommitOutcome.stay,
    MatchChanged() || RoundExists() || ConflictRetry() => CommitOutcome.close,
  },
  CommitInvalid() || CommitBusy() || CommitOffline() || CommitTooLarge() || CommitGone() => CommitOutcome.stay,
};

/// Menjalankan hasil non-`saved`: toast, laporan `needPin` ke sesi co-host. Pemanggil menutup layar sendiri kalau
/// hasilnya [CommitOutcome.close] (layarnya yang tahu cara menutup: `context.pop` / `Navigator.pop`).
/// [context] harus masih terpasang.
CommitOutcome settleCommit(BuildContext context, WidgetRef ref, CommitResult result, {double? toastBottom}) =>
    _settle(Overlay.of(context), ProviderScope.containerOf(context, listen: false), result, toastBottom: toastBottom);

CommitOutcome _settle(OverlayState overlay, ProviderContainer container, CommitResult result, {double? toastBottom}) {
  final outcome = commitOutcomeOf(result);
  if (result is CommitNeedPin) container.read(coHostSessionProvider.notifier).onCommit(result);
  final notice = commitNoticeOf(result);
  if (notice != null) showMabarToastIn(overlay, notice.text, icon: notice.icon, bottom: toastBottom);
  return outcome;
}

/// Menunggu [commit]. Mode sendiri menjawab sinkron (`SynchronousFuture`): [onWaiting] tidak pernah dipanggil, jadi
/// tidak ada "Menyimpan…" yang sempat tampil (perilaku 3.10). Mode bersama: [onWaiting] true selama relay belum
/// menjawab (maks. 10 detik), lalu false.
Future<CommitResult> awaitCommit(Future<CommitResult> commit, void Function(bool waiting) onWaiting) async {
  CommitResult? now;
  unawaited(commit.then((r) => now = r, onError: (_) {}));
  if (now case final r?) return r;
  onWaiting(true);
  try {
    return await commit;
  } finally {
    onWaiting(false);
  }
}

/// Untuk sheet yang menunggu satu mutator: [saving] mengunci tombol dan menahan penutupan (`PopScope(canPop: !saving)`),
/// [settle] menjalankan hasilnya. Mode sendiri sinkron, jadi [saving] tidak pernah sempat true.
mixin CommitWaiting<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool saving = false;

  /// true = tersimpan, pemanggil menutup/lanjut sendiri. Selain itu toast, dan sheet tertutup (dengan [closeValue])
  /// kalau aksinya sudah tidak berlaku (bentrok, dicabut, PIN).
  Future<bool> settle(Future<CommitResult> commit, {Object? closeValue}) async {
    final result = await wait(commit);
    if (result is CommitSaved) return mounted;
    settleResult(result, closeValue: closeValue);
    return false;
  }

  /// Menunggu [commit] dengan [saving] menyala. Overlay dan sesi diambil sebelum menunggu: usap ke bawah menutup sheet
  /// tanpa lewat `PopScope`, dan hasilnya (offline, terlalu besar, bentrok) tetap harus tampil (AC-CH8).
  Future<CommitResult> wait(Future<CommitResult> commit) {
    _overlay = Overlay.maybeOf(context);
    _container = ProviderScope.containerOf(context, listen: false);
    return awaitCommit(commit, (w) {
      if (mounted) setState(() => saving = w);
    });
  }

  OverlayState? _overlay;
  ProviderContainer? _container;

  /// Hasil non-`saved` dari [wait]: toast, dan sheet menutup kalau aksinya sudah tidak berlaku.
  void settleResult(CommitResult result, {Object? closeValue}) {
    final overlay = _overlay;
    final container = _container;
    if (overlay == null || container == null || !overlay.mounted) return;
    final outcome = _settle(overlay, container, result);
    if (mounted && outcome == CommitOutcome.close) Navigator.pop(context, closeValue);
  }
}

/// Dialog ya/tidak yang tetap terbuka dan modal selama [run] berjalan (hasilnya datang dari relay): kedua tombol mati,
/// back tidak menutup. Hasil null = Batal. [busyLabel] menggantikan label tombol konfirmasi selama menunggu.
Future<T?> showBusyConfirm<T>(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String? busyLabel,
  bool destructive = false,
  bool barrierDismissible = false,
  required Future<T> Function() run,
}) => showBusyDialog<T>(
  context,
  barrierDismissible: barrierDismissible,
  run: run,
  builder: (busy, cancel, confirm) => MabarConfirmDialog(
    title: title,
    message: message,
    confirmLabel: busy ? busyLabel ?? confirmLabel : confirmLabel,
    destructive: destructive,
    busy: busy,
    onCancel: cancel,
    onConfirm: confirm,
  ),
);

/// Pola dialog tetap-terbuka untuk dialog dengan isi sendiri (Buat bagan): [builder] menerima keadaan sibuk dan aksi.
Future<T?> showBusyDialog<T>(
  BuildContext context, {
  bool barrierDismissible = false,
  required Future<T> Function() run,
  required Widget Function(bool busy, VoidCallback cancel, VoidCallback confirm) builder,
}) => showDialog<T>(
  context: context,
  useSafeArea: false,
  barrierDismissible: barrierDismissible,
  builder: (_) => _BusyDialog<T>(run: run, builder: builder),
);

/// [showBusyConfirm] untuk mutator: dialog tetap terbuka "Menyimpan…" sampai relay menjawab (keputusan 172, AC-CH14a),
/// lalu menutup dengan [CommitResult]-nya. Null = Batal. Pemanggil menjalankan [settleCommit] untuk yang bukan `saved`.
Future<CommitResult?> showCommitConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
  required Future<CommitResult> Function() commit,
}) => showBusyConfirm<CommitResult>(
  context,
  title: title,
  message: message,
  confirmLabel: confirmLabel,
  busyLabel: 'Menyimpan…',
  destructive: destructive,
  barrierDismissible: true,
  run: commit,
);

class _BusyDialog<T> extends StatefulWidget {
  final Future<T> Function() run;
  final Widget Function(bool busy, VoidCallback cancel, VoidCallback confirm) builder;

  const _BusyDialog({required this.run, required this.builder});

  @override
  State<_BusyDialog<T>> createState() => _BusyDialogState<T>();
}

class _BusyDialogState<T> extends State<_BusyDialog<T>> {
  bool _busy = false;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await widget.run();
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: !_busy, child: widget.builder(_busy, () => Navigator.of(context).pop(), _confirm));
}
