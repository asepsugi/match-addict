import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../services/live/co_host.dart';
import 'co_host_session.dart';

/// Akibat sebuah [CommitResult] bagi layar/sheet yang memanggil mutator (logic.md 22.4, 22.5.2; frame 24x/24y/24ab/
/// 24aj/24aa). `saved` = lanjut seperti biasa; `stay` = layar tetap terbuka dengan isian; `close` = layar/sheet tertutup.
enum CommitOutcome { saved, stay, close }

/// Toast yang menyertai hasil, atau null kalau tidak ada teks (invalid, busy, gone, versionMismatch, dicabut, PIN).
/// Host `gone` dan `versionMismatch` belum punya frame/teks: layar diam, isian tetap (keputusan review CH-5).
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
  CommitRevoked() || CommitDead() || CommitNeedPin() => CommitOutcome.close,
  CommitStale(:final outcome) => switch (outcome) {
    KeepOpen() => CommitOutcome.stay,
    MatchChanged() || RoundExists() || ConflictRetry() => CommitOutcome.close,
  },
  CommitInvalid() ||
  CommitBusy() ||
  CommitOffline() ||
  CommitTooLarge() ||
  CommitVersionMismatch() ||
  CommitGone() => CommitOutcome.stay,
};

/// Menjalankan hasil non-`saved`: toast, laporan `needPin` ke sesi co-host. Pemanggil menutup layar sendiri kalau
/// hasilnya [CommitOutcome.close] (layarnya yang tahu cara menutup: `context.pop` / `Navigator.pop`).
/// [context] harus masih terpasang.
CommitOutcome settleCommit(BuildContext context, WidgetRef ref, CommitResult result, {double? toastBottom}) {
  final outcome = commitOutcomeOf(result);
  if (result is CommitNeedPin) ref.read(coHostSessionProvider.notifier).onCommit(result);
  final notice = commitNoticeOf(result);
  if (notice != null) showMabarToast(context, notice.text, icon: notice.icon, bottom: toastBottom);
  return outcome;
}

/// Menunggu [commit]. Mode sendiri menjawab sinkron (`SynchronousFuture`): [onWaiting] tidak pernah dipanggil, jadi
/// tidak ada "Menyimpan…" yang sempat tampil (perilaku 3.10). Mode bersama: [onWaiting] true selama relay belum
/// menjawab (maks. 10 detik), lalu false.
Future<CommitResult> awaitCommit(Future<CommitResult> commit, void Function(bool waiting) onWaiting) async {
  CommitResult? now;
  unawaited(commit.then((r) => now = r));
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
    final result = await awaitCommit(commit, (w) {
      if (mounted) setState(() => saving = w);
    });
    if (!mounted) return false;
    if (result is CommitSaved) return true;
    if (settleCommit(context, ref, result) == CommitOutcome.close) Navigator.pop(context, closeValue);
    return false;
  }
}
