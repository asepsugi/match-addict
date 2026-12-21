import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/minute_ticker.dart';
import '../../core/theme/mabar_icons.dart';
import '../../core/theme/mabar_theme.dart';
import '../../core/widgets/mabar_controls.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../models/models.dart';
import '../../services/schedule/endless_round_generator.dart';
import '../../services/schedule/player_swap.dart';
import '../../services/live/co_host.dart';
import '../live/capabilities.dart';
import '../live/commit_feedback.dart';
import '../live/schedule_tag.dart';
import '../../core/widgets/mabar_ball.dart';
import '../live/co_host_sheet.dart';
import '../live/live_score.dart';
import '../live/shared_sync.dart';
import 'club_score_view.dart';
import 'mixed/manage_courts_sheet.dart';
import 'mixed/manage_players_sheet.dart';
import 'mixed/mexicano_guide_sheet.dart';
import 'mixed/mixed_guide_sheet.dart';
import 'mixed/resume_tournament_sheet.dart';
import 'mixed/swap_player_sheet.dart';
import 'schedule_widgets.dart';
import 'sparing_providers.dart';
import 'tournament_controller.dart';
import 'widgets/resting_list.dart';
import 'widgets/round_tabs.dart';
import 'widgets/schedule_match_row.dart';

enum _MenuAction { live, coHost, courts, guide, leave, finish }

/// Screen 06 · Jadwal Mixed — round dibuat satu per satu. Tab default = round terakhir; tombol bawah
/// selalu untuk round berikutnya dan menulis alasannya kalau belum bisa. Di halaman penonton (12h) baca saja.
class ScheduleMixedScreen extends ConsumerStatefulWidget {
  final TournamentConfig config;
  const ScheduleMixedScreen({super.key, required this.config});

  @override
  ConsumerState<ScheduleMixedScreen> createState() => _ScheduleMixedScreenState();
}

class _ScheduleMixedScreenState extends ConsumerState<ScheduleMixedScreen> {
  /// Null = round terakhir; kembali ke sana setelah Buat/Batalkan. Mengetuk tab round terakhir juga null, jadi
  /// penonton di round terakhir ikut pindah saat host membuat round baru.
  int? _selectedRound;
  MinuteTicker? _clock;

  /// Mode bersama: "Buat R…" menunggu relay (24u); mode sendiri sinkron, tidak pernah true.
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    // Provider tidak boleh diubah selama widget sedang dibangun, jadi turnamen dimulai sesudah frame ini.
    Future.microtask(() {
      // Hanya HP host yang menyiapkan turnamen; penonton dan co-host membaca yang sudah ada.
      if (!mounted || ref.read(capabilitiesProvider).role != AppRole.host) return;
      final before = ref.read(tournamentProvider);
      ref.read(tournamentProvider.notifier).startIfNeeded(widget.config);
      final after = ref.read(tournamentProvider);
      // Cara kerja muncul sendiri sekali, saat R1 baru saja dibuat dari Konfigurasi.
      if (after != null && !identical(before, after) && after.roundCount == 1) _showGuide(after);
    });
    // Kotak jam di strip court, daftar Prioritas, dan "Waktu habis" mengikuti jam sungguhan: ditik di setiap
    // pergantian menit sejak turnamen dimulai.
    _clock = MinuteTicker(
      clock: ref.read(clockProvider),
      origin: () => ref.read(tournamentProvider)?.tournament.createdAt,
      onTick: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _openMenu(BuildContext anchor, ActiveTournament active) async {
    final coHost = ref.read(capabilitiesProvider).role == AppRole.coHost;
    final picked = await showMabarMenu<_MenuAction>(
      anchor,
      items: [
        liveScoreMenuItem(ref, _MenuAction.live),
        ?coHostMenuItem(ref, _MenuAction.coHost),
        if (active.canManageCourts)
          const MabarMenuItem(icon: MabarIcons.squareSplitHorizontal, label: 'Kelola court', value: _MenuAction.courts),
        MabarMenuItem(
          icon: MabarIcons.info,
          label: active.config.mode == PartnerMode.mexicano ? 'Cara kerja Mexicano' : 'Cara kerja Mixed',
          value: _MenuAction.guide,
        ),
        // HP co-host (24q): memutus HP itu saja, turnamen host tidak berubah; Akhiri langsung di bawahnya tanpa garis.
        if (coHost)
          const MabarMenuItem(
            icon: MabarIcons.house,
            label: 'Keluar & mulai baru',
            value: _MenuAction.leave,
            dividerBefore: true,
          ),
        if (!active.tournament.isFinished)
          MabarMenuItem(
            icon: MabarIcons.flag,
            label: 'Akhiri turnamen',
            value: _MenuAction.finish,
            danger: true,
            dividerBefore: !coHost,
          ),
      ],
    );
    if (!mounted) return;
    switch (picked) {
      case _MenuAction.live:
        await openLiveScore(context, ref);
      case _MenuAction.coHost:
        await showCoHostSheet(context);
      case _MenuAction.courts:
        await showManageCourtsSheet(context);
      case _MenuAction.guide:
        await _showGuide(active);
      case _MenuAction.leave:
        await confirmLeaveCoHost(context);
      case _MenuAction.finish:
        final finished = await confirmFinishTournament(
          context,
          active,
          () => ref.read(tournamentProvider.notifier).finishNow(),
        );
        if (finished == null || !mounted) return;
        if (finished is! CommitSaved) {
          settleCommit(context, ref, finished);
          return;
        }
        context.push('/leaderboard');
      case null:
    }
  }

  Future<void> _showGuide(ActiveTournament active) => active.config.mode == PartnerMode.mexicano
      ? showMexicanoGuideSheet(context, active)
      : showMixedGuideSheet(context, active);

  Future<void> _generateNext() async {
    final result = await awaitCommit(ref.read(tournamentProvider.notifier).generateNextRound(), (waiting) {
      if (mounted) setState(() => _creating = waiting);
    });
    if (!mounted) return;
    // Bentrok "R5 sudah dibuat di HP lain" (24z): tab ikut data baru, toast dari hasilnya.
    if (result is! CommitSaved) settleCommit(context, ref, result);
    setState(() => _selectedRound = null);
  }

  Future<void> _cancelLastRound(int round) async {
    // Mexicano tidak bisa menambah pemain (keputusan 27): dialognya menyebut keluarkan pemain atau ubah skor (16e).
    final mexicano = widget.config.mode == PartnerMode.mexicano;
    final result = await showCommitConfirm(
      context,
      title: 'Batalkan R$round?',
      message: mexicano
          ? 'Jadwal R$round dihapus. Keluarkan pemain atau ubah skor R${round - 1}, lalu tekan "Buat R$round" lagi.'
          : 'Jadwal R$round dihapus. Tambahkan pemain yang baru datang lewat Kelola pemain, lalu tekan "Buat R$round" lagi.',
      confirmLabel: 'Batalkan R$round',
      destructive: true,
      commit: () => ref.read(tournamentProvider.notifier).cancelLastRound(),
    );
    if (result == null || !mounted) return;
    if (result is! CommitSaved) {
      settleCommit(context, ref, result);
      return;
    }
    setState(() => _selectedRound = null);
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(tournamentProvider);
    if (active == null || active.roundCount == 0) return const Scaffold(backgroundColor: MabarColors.paper);

    final caps = ref.watch(capabilitiesProvider);
    final watching = caps.readOnly;
    final isHost = caps.role == AppRole.host;
    final versionMismatch = ref.watch(sharedSyncViewProvider.select((v) => v?.status)) == SyncStatus.versionMismatch;
    // HP host bertag co-host dan diakhiri: subjudul tanpa olahraga (24aq).
    final hostTagged = isHost && ref.watch(coHostCountProvider) > 0;
    final clubScore = ref.watch(clubScoreProvider);
    final now = ref.read(clockProvider)();
    final finished = active.tournament.isFinished;
    final last = active.roundCount;
    final selected = (_selectedRound ?? last).clamp(1, last);
    final onLast = selected == last;
    final matches = active.matchesOfRound(selected);
    final played = matches.where((m) => m.status == MatchStatus.done || m.status == MatchStatus.wo).length;
    final pending = active.matchesOfRound(last).where((m) => m.status == MatchStatus.pending).length;
    final nextCourts = active.courtsAvailableAt(now).length;
    final timeUp = !finished && nextCourts == 0;

    void openScore(MatchGame m) => context.push('/score-input', extra: m.id);

    // Ikon tukar: hanya di HP host dan hanya di tim yang punya kandidat (penonton tanpa aksi, AC-T14).
    VoidCallback? swapAction(MatchGame m, Pair team) => !watching && PlayerSwap.canSwapTeam(active, m, team)
        ? () => showSwapPlayerSheet(context, active: active, match: m, team: team, now: now)
        : null;

    // Round terakhir: dari pemain aktif sekarang, dibagi menurut slot R(n+1). Round lewat: catatan saat
    // round itu dibuat.
    // Penonton turnamen yang diakhiri tidak tahu apakah R${last + 1} akan dimainkan: "Istirahat" tanpa prioritas (B-20,
    // 12l). Host (06m) tetap menulisnya karena bisa melanjutkan.
    final plainRest = watching && finished;
    final List<Widget> resting;
    // Sparing: papan skor klub di atas daftar (ikut tergulir, 13m) dan Istirahat per klub dua kolom.
    if (active.config.isSparing) {
      if (onLast) {
        // Per klub, bukan gabungan: tiap klub punya slot dan prioritasnya sendiri (AC-S11).
        final split = EndlessRoundGenerator.restingByClubAfterLastRound(active, now);
        List<RestingClub> column(
          List<Player> Function(({Club club, List<Player> priority, List<Player> later})) pick,
        ) => [
          for (final c in split) RestingClub(club: c.club.name, names: [for (final p in pick(c)) p.name]),
        ];
        // plainRest: satu daftar "Istirahat" berisi semua yang istirahat, bukan hanya yang diprioritaskan.
        final priority = column((c) => plainRest ? [...c.priority, ...c.later] : c.priority);
        final later = plainRest ? <RestingClub>[] : column((c) => c.later);
        resting = [
          if (priority.any((c) => c.names.isNotEmpty))
            RestingList.clubs(clubs: priority, priorityRound: plainRest ? null : last + 1),
          if (later.any((c) => c.names.isNotEmpty))
            RestingList.clubs(clubs: later, priorityRound: last + 1, later: true),
        ];
      } else {
        final past = [
          for (final c in active.restingPlayersByClub(selected))
            RestingClub(club: c.club.name, names: [for (final p in c.players) p.name]),
        ];
        resting = [if (past.any((c) => c.names.isNotEmpty)) RestingList.clubs(clubs: past)];
      }
    } else if (onLast) {
      final split = EndlessRoundGenerator.restingAfterLastRound(active, now);
      // plainRest: satu daftar "Istirahat" berisi semua yang istirahat, bukan hanya yang diprioritaskan.
      final first = plainRest ? [...split.priority, ...split.later] : split.priority;
      resting = [
        if (first.isNotEmpty)
          RestingList(names: [for (final p in first) p.name], priorityRound: plainRest ? null : last + 1),
        if (split.later.isNotEmpty && !plainRest)
          RestingList.later(names: [for (final p in split.later) p.name], nextRound: last + 1),
      ];
    } else {
      final ids = active.restingPlayerIdsByRound[selected] ?? const [];
      resting = [if (ids.isNotEmpty) RestingList(names: [for (final id in ids) active.playerName(id)])];
    }

    final Widget primary;
    if (active.canResume(now)) {
      primary = MabarButton(
        label: finished ? 'Lanjutkan turnamen' : 'Tambah jam',
        icon: MabarIcons.clock,
        onPressed: () => showResumeTournamentSheet(context, active),
      );
    } else if (_creating) {
      primary = MabarButton(label: 'Membuat R${last + 1}…', leading: const MabarSpinningBall(size: 20), onPressed: () {});
    } else if (pending > 0) {
      primary = MabarButton(
        label: 'Buat R${last + 1}',
        meta: '· tunggu $pending match',
        variant: MabarButtonVariant.wait,
      );
    } else {
      // Court yang habis di tengah: round berikutnya dapat court lebih sedikit dari round terakhir.
      // Sparing: yang dihitung court aktif C' (court yang muat, dibatasi pemain tiap klub), bukan court tersedia.
      final (club1, club2) = active.activePlayersByClub;
      final nextActive = active.config.isSparing
          ? ActiveTournament.sparingActiveCourts(courts: nextCourts, club1: club1.length, club2: club2.length)
          : nextCourts;
      final fewer = nextActive < active.matchesOfRound(last).map((m) => m.courtId).toSet().length;
      primary = MabarButton(
        label: 'Buat R${last + 1}',
        meta: fewer ? '· $nextActive court' : null,
        icon: MabarIcons.plus,
        onPressed: _generateNext,
      );
    }

    return ScheduleBackToHome(
      enabled: isHost,
      child: Scaffold(
        backgroundColor: MabarColors.paper,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MabarAppBar(
              title: 'Round $selected',
              subtitle: scheduleSubtitle(
                active,
                named: watching && !versionMismatch,
                withSport: !(hostTagged && finished),
              ),
              onBack: isHost ? () => context.go('/') : null,
              actions: [
                ScheduleTag(hideLive: active.isFinal(now)),
                if (!watching)
                  Builder(
                    builder: (anchor) => MabarIconButton(
                      icon: MabarIcons.dotsThree,
                      semanticLabel: 'Menu',
                      onPressed: () => _openMenu(anchor, active),
                    ),
                  ),
              ],
            ),
            RoundTabs(
              count: last,
              selected: selected,
              onSelect: (r) => setState(() => _selectedRound = r == last ? null : r),
              liveRound: !finished && !active.isRoundComplete(last) ? last : null,
              meta: timeUp ? 'Waktu habis' : '$played/${matches.length} match',
              metaAlert: timeUp,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  if (clubScore != null) ...[clubScoreOf(clubScore), const SizedBox(height: 16)],
                  for (final (i, m) in matches.indexed) ...[
                    if (i > 0) const SizedBox(height: 8),
                    ScheduleMatchRow(
                      active: active,
                      match: m,
                      now: now,
                      onTap: watching ? null : () => openScore(m),
                      onFill: !watching && m.status == MatchStatus.pending ? () => openScore(m) : null,
                      onSwapTop: swapAction(m, m.pair1),
                      onSwapBottom: swapAction(m, m.pair2),
                    ),
                  ],
                  for (final list in resting) ...[const SizedBox(height: 16), list],
                  // Hanya di tab round terakhir: di tab lain bisa terbaca membatalkan round yang dilihat.
                  if (!watching && onLast && active.canCancelLastRound) ...[
                    const SizedBox(height: 16),
                    Center(
                      child: MabarButton(
                        label: 'Batalkan R$last',
                        icon: MabarIcons.arrowCounterClockwise,
                        variant: MabarButtonVariant.ghost,
                        small: true,
                        onPressed: () => _cancelLastRound(last),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            MabarActionBar(
              children: watching
                  ? [Expanded(child: LeaderboardButton(isFinal: active.isFinal(now)))]
                  : [
                      MabarIconButton(
                        icon: MabarIcons.ranking,
                        semanticLabel: 'Klasemen',
                        solid: true,
                        onPressed: () => context.push('/leaderboard'),
                      ),
                      if (!finished)
                        MabarIconButton(
                          icon: MabarIcons.users,
                          semanticLabel: 'Pemain',
                          solid: true,
                          count: active.activePlayers.length,
                          onPressed: () => showManagePlayersSheet(context),
                        ),
                      Expanded(child: primary),
                    ],
            ),
          ],
        ),
      ),
    );
  }
}
