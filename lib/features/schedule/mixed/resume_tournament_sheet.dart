import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/mabar_icons.dart';
import '../../../core/widgets/mabar_controls.dart';
import '../../../core/widgets/mabar_layers.dart';
import '../../../models/models.dart';
import '../../../core/widgets/mabar_ball.dart';
import '../../live/commit_feedback.dart';
import '../tournament_controller.dart';
import '../widgets/extend_sheet_parts.dart';

/// Sheet 08c "Tambah jam" / "Lanjutkan turnamen" (Mixed) — tambah jam booking per court (sering cuma sebagian court
/// yang bisa diperpanjang), lalu turnamen aktif lagi tanpa mengulang. [archived] = dari Beranda, turnamen
/// sudah ditutup. Mengembalikan true kalau turnamen jadi dilanjutkan.
/// Judul dan tombol mengikuti pemicunya (A-17): turnamen belum berhenti (06l, 15f) = "Tambah jam"; sudah berhenti
/// (06m) atau dari Beranda = "Lanjutkan turnamen".
Future<bool> showResumeTournamentSheet(BuildContext context, ActiveTournament source, {bool archived = false}) async {
  final n = source.roundCount;
  final resumed = await showMabarSheet<bool>(
    context,
    title: _resuming(source, archived) ? 'Lanjutkan turnamen' : 'Tambah jam',
    subtitle: 'Skor & klasemen ${n == 1 ? 'R1' : 'R1–R$n'} tetap',
    builder: (_) => _ResumeTournament(source: source, archived: archived),
  );
  return resumed ?? false;
}

bool _resuming(ActiveTournament source, bool archived) => archived || source.tournament.isFinished;

class _ResumeTournament extends ConsumerStatefulWidget {
  final ActiveTournament source;
  final bool archived;

  const _ResumeTournament({required this.source, required this.archived});

  @override
  ConsumerState<_ResumeTournament> createState() => _ResumeTournamentState();
}

class _ResumeTournamentState extends ConsumerState<_ResumeTournament> with CommitWaiting {
  /// Tambahan jam per court id.
  final Map<String, int> _extraHours = {};

  ActiveTournament get _source => widget.source;

  Map<String, int> get _extraMinutes => {for (final e in _extraHours.entries) e.key: e.value * 60};

  Future<void> _resume() async {
    final saved = await settle(
      ref.read(tournamentProvider.notifier).resume(_extraMinutes, from: widget.archived ? _source : null),
      closeValue: false,
    );
    if (saved && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.read(clockProvider)();
    final ahead = _source.capacityAhead(now, _extraMinutes);
    final n = _source.roundCount;
    final unplayed = _source.matches.where((m) => m.status == MatchStatus.cancelled).length;

    // Sparing: klub yang membatasi disebut namanya (15j); turnamen biasa menyebut jumlah pemain.
    final limiting = _source.sparingLimitingClub;
    final limitedBy = limiting == null
        ? '${_source.activePlayers.length} pemain'
        : '${limiting.name} ${_source.activePlayersOfClub(limiting.id).length} pemain';
    final facts = [
      if (ahead.rounds == 1) '1 round (R${n + 1})' else '${ahead.rounds} round (R${n + 1}–R${n + ahead.rounds})',
      if (ahead.matchesPerRound < ahead.courts)
        'maks ${ahead.matchesPerRound} match per round ($limitedBy)'
      else if (ahead.fewerCourtsFrom != null)
        '${ahead.courts} court, berkurang mulai R${n + ahead.fewerCourtsFrom!}'
      else
        '${ahead.courts} court',
    ].join(' · ');
    final unplayedNote = unplayed > 0 ? '$unplayed match yang belum dimainkan bisa diisi lagi' : null;

    return PopScope(
      canPop: !saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CourtHoursGroup(
            active: _source,
            now: now,
            extraHours: _extraHours,
            onChanged: (id, h) => setState(() => _extraHours[id] = h),
          ),
          const SizedBox(height: 16),
          if (ahead.matches > 0)
            SheetEstimate(number: ahead.matches, label: 'match lagi', lines: [facts, ?unplayedNote])
          else
            SheetEstimateEmpty(unplayedNote ?? 'Tambah jam minimal satu court'),
          const SizedBox(height: 16),
          if (saving)
            MabarButton(label: 'Menyimpan…', leading: const MabarSpinningBall(size: 20), onPressed: () {})
          else
            MabarButton(
              label: _resuming(_source, widget.archived) ? 'Lanjutkan' : 'Tambah jam',
              icon: _resuming(_source, widget.archived) ? MabarIcons.play : MabarIcons.clock,
              onPressed: ahead.matches > 0 || unplayed > 0 ? _resume : null,
            ),
        ],
      ),
    );
  }
}
