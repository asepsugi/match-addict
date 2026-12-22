import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/mabar_theme.dart';
import '../../../core/widgets/mabar_controls.dart';
import '../../../core/widgets/mabar_group.dart';
import '../../../core/widgets/mabar_layers.dart';
import '../../../models/models.dart';
import '../../../services/live/co_host.dart';
import '../../../services/ranking/group_knockout_ranking.dart';
import '../../live/commit_feedback.dart';
import '../widgets/schedule_match_row.dart';
import '../tournament_controller.dart';
import 'gk_labels.dart';
import 'seeding_sheet.dart';

/// "Buat bagan" (20e → 20g / 20i–20l, 3 grup: 23c → 23d): sheet pilih slot kalau ada seri yang harus dipilih host (3
/// grup: selalu, sheet juara + wildcard), lalu dialog kunci. Pilihan hanya hidup di sini sampai dialog dikonfirmasi;
/// batal atau app ditutup = tanpa perubahan (AC-G7). Seeding diturunkan service (`bracketSeeding`), bukan di widget.
/// Mengembalikan true kalau bagan dibuat.
Future<bool> startCreateBracket(BuildContext context, WidgetRef ref) async {
  final plan = ref.read(qualifierPlanProvider);
  if (plan == null) return false;
  final threeGroups = ref.read(tournamentProvider)!.config.groupKnockout?.groupCount == 3;
  var picks = <int, List<String>>{};
  var wildcards = <String>[];
  while (true) {
    final hasSheet = threeGroups || plan.picks.isNotEmpty;
    if (threeGroups) {
      final chosen = await showSeedingSheet(
        context,
        ref.read(tournamentProvider)!,
        plan,
        initial: (picks: picks, wildcards: wildcards),
      );
      if (chosen == null || !context.mounted) return false;
      (picks, wildcards) = (chosen.picks, chosen.wildcards);
    } else if (plan.picks.isNotEmpty) {
      final chosen = await showQualifierPickSheet(context, ref.read(tournamentProvider)!, plan, initial: picks);
      if (chosen == null || !context.mounted) return false;
      picks = chosen;
    }
    // Batal di dialog kembali ke sheet dengan pilihan tetap (20j); tanpa sheet berarti selesai.
    final active = ref.read(tournamentProvider)!;
    final seeding = GroupKnockoutRanking.bracketSeeding(active, picks, wildcards);
    if (seeding == null) return false;
    final result = await showBuildBracketDialog(
      context,
      active,
      seeding,
      () => ref.read(tournamentProvider.notifier).createBracket(picks, wildcards),
    );
    if (!context.mounted) return false;
    if (result != null) {
      if (result is CommitSaved) return true;
      // Bentrok / tanpa internet / dicabut: toast, pilihan slot tidak disimpan (AC-G7), alur selesai.
      settleCommit(context, ref, result);
      return false;
    }
    if (!hasSheet) return false;
  }
}

String _pairName(ActiveTournament a, Pair p) => pairNames(a, p).join(' · ');

/// Dialog 20g/20k/20o/23d/23g: match babak pertama bagan dan akibatnya. Tetap terbuka "Menyimpan…" sampai [create]
/// dijawab (AC-CH14a); null = Batal.
Future<CommitResult?> showBuildBracketDialog(
  BuildContext context,
  ActiveTournament active,
  Seeding seeding,
  Future<CommitResult> Function() create,
) {
  final rows = gkBracketPreview(active, seeding, nameOf: (p) => _pairName(active, p));
  return showBusyDialog<CommitResult>(
    context,
    barrierDismissible: true,
    run: create,
    builder: (busy, cancel, confirm) =>
        BuildBracketDialog(rows: rows, busy: busy, onCancel: cancel, onConfirm: confirm),
  );
}

/// `.dialog` dengan `.bracket` — isi [showBuildBracketDialog]; publik untuk golden.
class BuildBracketDialog extends StatelessWidget {
  final List<BracketPreviewRow> rows;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  /// Menunggu relay: kedua tombol mati, tombol konfirmasi "Menyimpan…".
  final bool busy;

  const BuildBracketDialog({
    super.key,
    required this.rows,
    required this.onCancel,
    required this.onConfirm,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final slot = MabarType.numM.copyWith(fontSize: 13, fontWeight: FontWeight.w800, color: MabarColors.ink3);
    final name = MabarType.body.copyWith(fontSize: 15, color: MabarColors.ink);
    // `.bracket.wc`: kolom slot 58 hanya di bagan dengan wildcard ("WC2 · B3"), selain itu 24.
    final slotWidth = rows.any((r) => r.slot1.contains('·') || r.slot2.contains('·')) ? 58.0 : 24.0;
    Widget line(String s, String n) => Row(
      children: [
        SizedBox(
          width: slotWidth,
          child: Text(s, style: slot),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: name),
        ),
      ],
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Buat bagan?', style: MabarType.dialogTitle.copyWith(color: MabarColors.ink)),
            const SizedBox(height: 8 + 2),
            for (final (i, r) in rows.indexed)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: i == 0
                    ? null
                    : const BoxDecoration(
                        border: Border(top: BorderSide(color: MabarColors.line)),
                      ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 36,
                      child: Text(r.code, style: MabarType.numM.copyWith(fontSize: 15, color: MabarColors.ink)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [line(r.slot1, r.name1), const SizedBox(height: 2), line(r.slot2, r.name2)],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4 + 8),
            Text(
              'Skor fase grup tidak bisa diubah setelah bagan dibuat.',
              style: MabarType.body.copyWith(fontSize: 15, height: 1.5, color: MabarColors.ink2),
            ),
            const SizedBox(height: 8 + 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                MabarTextButton(label: 'Batal', tone: MabarTextTone.neutral, onPressed: busy ? null : onCancel),
                const SizedBox(width: 4),
                MabarTextButton(label: busy ? 'Menyimpan…' : 'Buat bagan', onPressed: busy ? null : onConfirm),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Sheet 20i–20l: pilih pasangan untuk slot yang seri. Mengembalikan pilihan per grup (ketukan berurutan), null = Batal
/// atau ditutup.
Future<Map<int, List<String>>?> showQualifierPickSheet(
  BuildContext context,
  ActiveTournament active,
  QualifierPlan plan, {
  Map<int, List<String>> initial = const {},
}) => showMabarSheetRoute<Map<int, List<String>>>(
  context,
  builder: (_) => QualifierPickSheet(active: active, picks: plan.picks, initial: initial),
);

/// Isi [showQualifierPickSheet]; publik untuk golden.
class QualifierPickSheet extends StatefulWidget {
  final ActiveTournament active;
  final List<OpenPick> picks;
  final Map<int, List<String>> initial;

  const QualifierPickSheet({super.key, required this.active, required this.picks, this.initial = const {}});

  @override
  State<QualifierPickSheet> createState() => _QualifierPickSheetState();
}

class _QualifierPickSheetState extends State<QualifierPickSheet> {
  late final Map<int, List<String>> _taps = {
    for (final e in widget.initial.entries) e.key: [...e.value],
  };

  @override
  Widget build(BuildContext context) {
    final picks = widget.picks;
    final single = picks.length == 1;
    final missing = gkMissingSlots(picks, _taps);
    return MabarSheet(
      title: gkPickTitle(picks),
      subtitle: single ? gkPickSubtitle(picks.single, widget.active.matches) : null,
      // `flex: 1` dan `flex: 2` CSS membagi sisa lebar setelah padding 20 + 20 tiap tombol (pola sheet WO); alasan tombol
      // mati ikut di labelnya (20i).
      footer: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0, padding = 40.0;
          final share = (constraints.maxWidth - gap - 2 * padding) / 3;
          return Row(
            children: [
              SizedBox(
                width: padding + share,
                child: MabarButton(
                  label: 'Batal',
                  variant: MabarButtonVariant.secondary,
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: gap),
              Expanded(
                child: MabarButton(
                  label: missing == null ? 'Buat bagan' : 'Buat bagan · $missing',
                  onPressed: missing == null ? () => Navigator.pop(context, _taps) : null,
                ),
              ),
            ],
          );
        },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...qualifierPickSections(widget.active, picks, _taps, (pick, id) {
            setState(() => _taps[pick.group] = gkTap(pick, _taps[pick.group] ?? const [], id));
          }),
        ],
      ),
    );
  }
}

/// Bagian pilihan seri per grup (20i, 20l; 3 grup 23e): label "Grup A" kalau lebih dari satu grup, lalu satu
/// `MabarOption` per kandidat. [taps] = ketukan per grup; [onTap] mengubahnya.
List<Widget> qualifierPickSections(
  ActiveTournament active,
  List<OpenPick> picks,
  Map<int, List<String>> taps,
  void Function(OpenPick pick, String id) onTap,
) {
  final single = picks.length == 1;
  Widget option(OpenPick pick, String id) {
    final mine = taps[pick.group] ?? const <String>[];
    final at = mine.indexOf(id);
    final pair = active.pairById(id);
    return MabarOption(
      label: pair == null ? '' : _pairName(active, pair),
      selected: at >= 0,
      slot: at >= 0 ? '${GroupKnockout.letter(pick.group)}${pick.slots[at]}' : null,
      onTap: () => onTap(pick, id),
    );
  }

  return [
    for (final (n, pick) in picks.indexed) ...[
      if (n > 0) const SizedBox(height: 16),
      if (!single) ...[MabarGroupLabel('Grup ${GroupKnockout.letter(pick.group)}'), const SizedBox(height: 8)],
      for (final (i, id) in pick.candidates.indexed) ...[if (i > 0) const SizedBox(height: 16), option(pick, id)],
    ],
  ];
}
