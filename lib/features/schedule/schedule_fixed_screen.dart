import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/minute_ticker.dart';
import '../../core/theme/mabar_icons.dart';
import '../../core/theme/mabar_theme.dart';
import '../../core/widgets/mabar_controls.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../models/models.dart';
import '../../services/live/co_host.dart';
import '../live/capabilities.dart';
import '../live/commit_feedback.dart';
import '../live/schedule_tag.dart';
import '../live/co_host_sheet.dart';
import '../live/live_score.dart';
import '../../services/schedule/knockout_bracket.dart';
import '../../services/storage/tournament_limits.dart';
import '../live/shared_sync.dart';
import 'club_score_view.dart';
import 'fixed/add_rounds_sheet.dart';
import 'group_knockout/bagan_view.dart';
import 'group_knockout/create_bracket_flow.dart';
import 'group_knockout/gk_labels.dart';
import 'group_knockout/playoff_format_sheet.dart';
import 'sparing_providers.dart';
import 'schedule_widgets.dart';
import 'tournament_controller.dart';
import 'widgets/resting_list.dart';
import 'widgets/round_tabs.dart';
import 'widgets/schedule_match_row.dart';

enum _MenuAction { live, coHost, playoff, leave, finish }

/// Screen 05 · Jadwal Fixed — round-robin penuh sudah dibuat. Semua round bisa dibuka lewat tab, tapi
/// round di depan round berjalan terkunci sampai semua skor round itu terisi. Setelah semua terisi, Tambah round
/// (06v) membuat round per putaran. Di halaman penonton (12i) baca saja.
class ScheduleFixedScreen extends ConsumerStatefulWidget {
  final TournamentConfig config;
  const ScheduleFixedScreen({super.key, required this.config});

  @override
  ConsumerState<ScheduleFixedScreen> createState() => _ScheduleFixedScreenState();
}

class _ScheduleFixedScreenState extends ConsumerState<ScheduleFixedScreen> {
  /// Pilihan tab bertahan; tidak pindah otomatis saat round selesai. [_bagan] = tab Bagan (Grup + Gugur).
  int? _selectedRound;
  static const _bagan = -1;
  MinuteTicker? _clock;

  @override
  void initState() {
    super.initState();
    // Provider tidak boleh diubah selama widget sedang dibangun, jadi turnamen dimulai sesudah frame ini.
    Future.microtask(() {
      // Hanya HP host yang menyiapkan turnamen; penonton dan co-host membaca yang sudah ada.
      if (mounted && ref.read(capabilitiesProvider).role == AppRole.host) {
        ref.read(tournamentProvider.notifier).startIfNeeded(widget.config);
      }
    });
    // Kotak jam di strip court mengikuti jam sungguhan: ditik di setiap pergantian menit sejak turnamen dimulai.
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

  Future<void> _openMenu(BuildContext anchor, bool finished) async {
    final coHost = ref.read(capabilitiesProvider).role == AppRole.coHost;
    final picked = await showMabarMenu<_MenuAction>(
      anchor,
      items: [
        liveScoreMenuItem(ref, _MenuAction.live),
        ?coHostMenuItem(ref, _MenuAction.coHost),
        // 23m: ada di fase grup dan fase playoff selama belum diakhiri, bersama Akhiri turnamen.
        if (!finished && ref.read(tournamentProvider)?.config.isGroupKnockout == true)
          const MabarMenuItem(icon: MabarIcons.trophy, label: 'Format playoff', value: _MenuAction.playoff),
        // HP co-host (24q, 24w, 24av): memutus HP itu saja; Akhiri langsung di bawahnya tanpa garis.
        if (coHost)
          const MabarMenuItem(
            icon: MabarIcons.house,
            label: 'Keluar & mulai baru',
            value: _MenuAction.leave,
            dividerBefore: true,
          ),
        if (!finished)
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
      case _MenuAction.playoff:
        await showPlayoffSheet(context);
      case _MenuAction.leave:
        await confirmLeaveCoHost(context);
      case _MenuAction.finish:
        final active = ref.read(tournamentProvider);
        if (active == null) return;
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

  /// Tambah round (06v → 06w): round baru ada di depan, jadi tab kembali mengikuti round berjalan (R15).
  Future<void> _addRounds(ActiveTournament active) async {
    if (await showAddRoundsSheet(context, active) && mounted) setState(() => _selectedRound = null);
  }

  /// Buat bagan (20e): pilih slot kalau perlu, dialog kunci, lalu Jadwal terbuka di tab Bagan (21a).
  Future<void> _createBracket() async {
    if (await startCreateBracket(context, ref) && mounted) setState(() => _selectedRound = _bagan);
  }

  /// Pasangan yang istirahat di [round], per klub menurut urutan `config.clubs` (klub pertama di kiri).
  List<RestingClub> _restingByClub(ActiveTournament active, int round) => [
    for (final c in active.restingPairsByClub(round))
      RestingClub(club: c.club.name, names: [for (final p in c.pairs) pairNames(active, p).join(' · ')]),
  ];

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(tournamentProvider);
    if (active == null) return const Scaffold(backgroundColor: MabarColors.paper);

    final caps = ref.watch(capabilitiesProvider);
    final watching = caps.readOnly;
    final isHost = caps.role == AppRole.host;
    final versionMismatch = ref.watch(sharedSyncViewProvider.select((v) => v?.status)) == SyncStatus.versionMismatch;
    // HP host bertag co-host dan diakhiri: subjudul tanpa olahraga (24aq).
    final hostTagged = isHost && ref.watch(coHostCountProvider) > 0;
    final now = ref.read(clockProvider)();
    final finished = active.tournament.isFinished;
    final current = active.currentRound;
    final live = !finished && !active.isRoundComplete(current);
    // Grup + Gugur: tab Bagan = nomor tab setelah round terakhir; isinya bukan daftar match round.
    final gk = active.config.isGroupKnockout;
    // Tab Bagan ada sejak jadwal dibuat, paling kanan (keputusan 153); penonton live tanpa tab Bagan (AC-G17): hanya
    // Jadwal per round + Klasemen.
    final showBagan = gk && !watching;
    final onBagan = showBagan && _selectedRound == _bagan;
    final picked = _selectedRound == _bagan ? null : _selectedRound;
    final selected = onBagan ? active.roundCount + 1 : (picked ?? current).clamp(1, active.roundCount);
    final locked = !onBagan && !finished && selected > current;
    final matches = onBagan ? const <MatchGame>[] : active.matchesOfRound(selected);
    final played = matches.where((m) => m.status == MatchStatus.done || m.status == MatchStatus.wo).length;
    final byePairId = active.byePairIdByRound[selected];
    final canCreateBracket = !watching && active.canCreateBracket;
    final byePair = byePairId == null ? null : active.pairById(byePairId);
    // Sparing: papan skor klub di atas daftar (ikut tergulir) dan Istirahat dua kolom per klub (13k).
    final clubScore = ref.watch(clubScoreProvider);
    final restingClubs = clubScore == null ? null : _restingByClub(active, selected);

    void openScore(MatchGame m) => context.push('/score-input', extra: m.id);

    Widget faded(double opacity, Widget child) => locked ? Opacity(opacity: opacity, child: child) : child;

    return ScheduleBackToHome(
      enabled: isHost,
      child: Scaffold(
        backgroundColor: MabarColors.paper,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MabarAppBar(
              title: !gk
                  ? 'Round $selected'
                  : (onBagan ? 'Bagan' : KnockoutBracket.roundTitle(active, selected)),
              subtitle: !gk
                  ? scheduleSubtitle(active, named: watching && !versionMismatch, withSport: !(hostTagged && finished))
                  : (onBagan ? gkBaganSubtitle(active) : gkRoundSubtitle(active, selected)),
              onBack: isHost ? () => context.go('/') : null,
              actions: [
                ScheduleTag(hideLive: active.isFinal(now)),
                if (!watching)
                  Builder(
                    builder: (anchor) => MabarIconButton(
                      icon: MabarIcons.dotsThree,
                      semanticLabel: 'Menu',
                      // Setelah diakhiri menunya tinggal Live score (12f).
                      onPressed: () => _openMenu(anchor, finished),
                    ),
                  ),
              ],
            ),
            RoundTabs(
              count: active.roundCount,
              selected: selected,
              onSelect: (r) => setState(() => _selectedRound = r > active.roundCount ? _bagan : r),
              liveRound: live ? current : null,
              isFuture: finished ? null : (r) => r > current && r <= active.roundCount,
              meta: onBagan ? gkBaganMeta(active) : '$played/${matches.length} match',
              labelOf: gk ? (r) => KnockoutBracket.roundTab(active, r) : null,
              extraTab: showBagan ? 'Bagan' : null,
            ),
            // Titik sambung GG-9: tab Bagan mengisi seluruh badan; daftar round di bawah tidak dipakai di tab ini.
            if (onBagan)
              Expanded(
                child: BaganView(
                  active: active,
                  onOpenMatch: watching ? null : openScore,
                  onOpenRound: watching ? null : (r) => showRoundFormatSheet(context, r),
                ),
              )
            else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  if (clubScore != null) ...[clubScoreOf(clubScore), const SizedBox(height: 16)],
                  if (locked) ...[
                    Row(
                      children: [
                        const Icon(MabarIcons.lockSimple, size: MabarSize.iconInButton, color: MabarColors.ink3),
                        const SizedBox(width: 8),
                        Text(
                          'Terbuka setelah semua skor R${active.lockedBy(selected) ?? selected - 1} terisi',
                          style: MabarType.body.copyWith(fontSize: 14, color: MabarColors.ink3),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  faded(
                    0.5,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, m) in matches.indexed) ...[
                          if (i > 0) const SizedBox(height: 8),
                          ScheduleMatchRow(
                            active: active,
                            match: m,
                            now: now,
                            onTap: watching || !active.canOpenScore(m) ? null : () => openScore(m),
                            onFill: watching || !active.canOpenScore(m) || m.status != MatchStatus.pending
                                ? null
                                : () => openScore(m),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (restingClubs != null) ...[
                    if (restingClubs.any((c) => c.names.isNotEmpty)) ...[
                      const SizedBox(height: 16),
                      faded(0.6, RestingList.clubs(clubs: restingClubs)),
                    ],
                  ] else if (byePair != null) ...[
                    const SizedBox(height: 16),
                    faded(0.6, RestingList(names: [pairNames(active, byePair).join(' · ')])),
                  ],
                ],
              ),
            ),
            MabarActionBar(
              // Semua match terisi dan belum diakhiri (06v): Klasemen jadi ikon, seperti Mixed saat waktu habis.
              children: canCreateBracket
                  ? [
                      MabarIconButton(
                        icon: MabarIcons.ranking,
                        semanticLabel: 'Klasemen',
                        solid: true,
                        onPressed: () => context.push('/leaderboard'),
                      ),
                      Expanded(
                        child: MabarButton(label: 'Buat bagan', icon: MabarIcons.trophy, onPressed: _createBracket),
                      ),
                    ]
                  : !watching && active.waitsForBracket
                  // C-17 (20b): bagan butuh semua match grup terisi; N = match grup Belum di semua round grup.
                  ? [
                      MabarIconButton(
                        icon: MabarIcons.ranking,
                        semanticLabel: 'Klasemen',
                        solid: true,
                        onPressed: () => context.push('/leaderboard'),
                      ),
                      Expanded(
                        child: MabarButton(
                          label: 'Buat bagan',
                          meta: '· tunggu ${active.pendingGroupMatches} match',
                          variant: MabarButtonVariant.wait,
                        ),
                      ),
                    ]
                  : !watching && active.canAddRounds
                  ? [
                      MabarIconButton(
                        icon: MabarIcons.ranking,
                        semanticLabel: 'Klasemen',
                        solid: true,
                        onPressed: () => context.push('/leaderboard'),
                      ),
                      Expanded(
                        child: MabarButton(
                          label: 'Tambah round',
                          icon: MabarIcons.plus,
                          // A-7: mati di batas pemain total (tanpa teks baru).
                          onPressed: active.config.players.length >= TournamentLimits.maxPlayersToAdd
                              ? null
                              : () => _addRounds(active),
                        ),
                      ),
                    ]
                  : [Expanded(child: LeaderboardButton(isFinal: active.isFinal(now)))],
            ),
          ],
        ),
      ),
    );
  }
}
