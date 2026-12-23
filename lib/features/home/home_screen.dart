import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/theme/mabar_theme.dart';
import '../../core/widgets/mabar_group.dart';
import '../../core/widgets/mabar_layers.dart';
import '../../models/models.dart';
import '../../services/ranking/club_score.dart';
import '../../services/schedule/knockout_bracket.dart';
import '../live/co_host_mode.dart';
import '../live/handover.dart';
import '../live/host_link_notice.dart';
import '../live/live_host_controller.dart';
import '../live/shared_sync.dart';
import '../schedule/mixed/resume_tournament_sheet.dart';
import '../schedule/sparing_providers.dart';
import '../schedule/tournament_controller.dart';
import '../share/share_content.dart';
import 'address_moved.dart';
import 'app_install.dart';
import 'ios_install_sheet.dart';
import 'start_new_dialog.dart';
import 'widgets/court_banner.dart';
import 'widgets/home_panel.dart';

/// Status pasang PWA. Provider supaya golden bisa menampilkan baris pasang (di `flutter test` implementasinya
/// stub yang selalu `none`).
final appInstallModeProvider = Provider<ValueListenable<AppInstallMode>>((ref) => appInstallMode);

/// Halaman dibuka dari alamat lama. Provider supaya bisa diuji tanpa browser.
final addressMovedProvider = Provider<bool>((ref) => isOldAddress(Uri.base));

/// Screen 01 · Beranda — lapangan di atas, panel main di bawah (zona jempol). Banner menggambar olahraga
/// yang dipilih, atau olahraga turnamen yang sedang berjalan beserta info round-nya. Panel: pilih olahraga
/// + satu tombol mulai, lalu baris turnamen terakhir (Mixed) dan pasang di HP (web) dalam satu grup.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Null = belum diubah host: ikut turnamen berjalan, lalu turnamen terakhir, lalu Tennis.
  SportType? _picked;

  @override
  void initState() {
    super.initState();
    // 24bf: link host ditolak karena turnamen lain berjalan; `main()` sudah menghapus penandanya, jadi sekali saja.
    if (ref.read(hostLinkNoticeProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showMabarToast(context, 'Ada turnamen berjalan · Serah terima host tertunda', icon: MabarIcons.info);
      });
    }
  }

  SportType _sport(ActiveTournament? active, ActiveTournament? last) =>
      _picked ?? active?.config.sport ?? last?.config.sport ?? SportType.tennis;

  /// Nama turnamen, atau "Padel · Mixed · 8 pemain" (jumlah pemain aktif sekarang) kalau tanpa nama.
  static String _summary(ActiveTournament t) =>
      t.config.name ?? '${t.config.sport.label} · ${shareModeLabel(t.config)} · ${t.activePlayers.length} pemain';

  static String _lastSubtitle(ActiveTournament t) => 'Selesai di R${t.roundCount} · tambah jam untuk lanjut';

  /// Judul baris turnamen terakhir sparing tanpa nama (15x): "PB Garuda **10 – 6** Matcha Club" + subjudul 01c.
  /// `titleWidget` menggantikan judul dan subjudul sekaligus, jadi subjudulnya ikut ditulis di sini.
  static Widget _lastClubsTitle(ClubResult r, String subtitle) {
    final title = MabarType.body.copyWith(color: MabarColors.ink);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            style: title,
            children: [
              TextSpan(text: '${r.first.club.name} '),
              TextSpan(
                text: r.scoreLabel,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(text: ' ${r.second.club.name}'),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(subtitle, style: MabarType.caption),
      ],
    );
  }

  /// Untuk dialog 01h/14y: "PB Garuda vs Matcha Club" (sparing tanpa nama), nama turnamen, atau "Padel · Mixed"
  /// ("Padel · Group - Playoff" di Grup + Gugur, 22u). Judul banner dan dialog = nama babak (22t, 22u).
  static String _label(ActiveTournament t) {
    final clubs = t.config.clubs;
    if (t.config.name == null && clubs != null && clubs.length == 2) return '${clubs[0].name} vs ${clubs[1].name}';
    return t.config.name ?? '${t.config.sport.label} · ${shareModeLabel(t.config)}';
  }

  /// Slot turnamen aktif cuma satu, jadi memulai turnamen baru membuang yang sedang berjalan; dialog 01h
  /// menyebut turnamen mana yang akan hilang.
  Future<void> _start(SportType sport, ActiveTournament? active) async {
    // Turnamen yang sudah diakhiri dengan co-host yang slotnya masih terisi: dialog serah juga (19O, keputusan 177,
    // 22.8a "juga dari slot terakhir"). Turnamennya bisa di slot aktif atau sudah pindah ke terakhir (`close()`, 22.4a):
    // yang dicari yang id-nya = `LiveSession.tournamentId`.
    final rows = ref.read(handoverProvider.notifier).rows();
    final target = active ?? (rows == null ? null : _handoverTarget());
    if (target != null && (active != null || rows != null)) {
      final proceed = await showStartNewDialog(
        context,
        turnamen: active == null
            ? _label(target)
            : '${_label(target)}, ${KnockoutBracket.roundTitle(target, target.currentRound)}',
        archived: active == null,
        rows: rows,
      );
      if (!proceed) return;
      // Tanpa host baru: co-host dicabut (no-op kalau sudah diserahkan atau turnamen berjalan, live-nya dihapus sendiri).
      await ref.read(liveHostProvider.notifier).startWithoutHandover();
      if (!mounted) return;
    }
    // Turnamen yang sudah diakhiri tidak dibuang: pindah ke turnamen terakhir, sama dengan "Selesai" di Bagikan.
    final controller = ref.read(tournamentProvider.notifier);
    if (ref.read(tournamentProvider)?.tournament.isFinished ?? false) await controller.close();
    if (mounted) context.push('/setup-peserta', extra: sport);
  }

  ActiveTournament? _handoverTarget() {
    final id = ref.read(liveSessionProvider)?.tournamentId;
    for (final t in [ref.read(tournamentProvider), ref.read(lastFinishedProvider)]) {
      if (t != null && t.tournament.isFinished && t.tournament.id == id) return t;
    }
    return null;
  }

  Future<void> _resumeLast(ActiveTournament last) async {
    if (!await showResumeTournamentSheet(context, last, archived: true)) return;
    final resumed = ref.read(tournamentProvider);
    if (resumed != null && mounted) context.push('/schedule', extra: resumed.config);
  }

  @override
  Widget build(BuildContext context) {
    // Turnamen yang belum ditutup, dibaca dari device saat app dibuka. Yang sudah diakhiri bukan turnamen berjalan
    // lagi: tampil sebagai turnamen terakhir, seperti sesudah "Selesai" di Bagikan.
    final stored = ref.watch(tournamentProvider);
    // Toast global untuk aksi co-host yang selesai di belakang layar: serah (pelepasan) dan data tidak sah (24as). Home
    // tetap terpasang di bawah layar lain, jadi toast muncul di mana pun host berada.
    ref.listen(handedOverNoticeProvider, (_, notice) {
      // Slot dari amplop `handed`, atau dari serah yang sedang berjalan di HP ini: teks selalu menyebut nomornya.
      final slot = notice?.slot;
      if (slot != null) showMabarToast(context, 'Diserahkan ke Co-host $slot');
    });
    ref.listen(invalidDataNoticeProvider, (prev, next) {
      if (next > (prev ?? 0)) showMabarToast(context, 'Co-host dicabut · perubahan tidak sah', icon: MabarIcons.info);
    });
    // Baris pasang disembunyikan selama browser ini memegang turnamen hasil serah (keputusan 177).
    final promoted = ref.watch(coHostPromotedProvider);
    final ended = stored?.tournament.isFinished ?? false;
    final active = ended ? null : stored;
    // Turnamen terakhir; hanya Mixed yang bisa dilanjutkan, dan tidak tampil bersama turnamen berjalan.
    final last = ended ? stored : ref.watch(lastFinishedProvider);
    final sport = _sport(active, last);
    // Skor klub dari ClubResult; hanya dibaca untuk sparing yang berjalan.
    final clubScore = active != null && active.config.isSparing ? ref.watch(clubScoreProvider) : null;
    // Turnamen terakhir Mixed sparing tanpa nama (15x): judul baris memuat skor klub. Bernama: nama saja (01a).
    final lastScore = active == null && last != null && last.config.isSparing && last.config.name == null
        ? ClubResult.of(last)
        : null;
    final installMode = ref.watch(appInstallModeProvider);
    // Klaim serah tertunda = baca saja (22.8a langkah 6): Mulai turnamen, Lanjutkan, dan turnamen terakhir disembunyikan.
    final readOnly = ref.watch(claimPendingProvider);

    final banner = CourtBanner(
      // Turnamen berjalan: banner mengikuti turnamen itu, bukan pilihan di panel.
      sport: active?.config.sport ?? sport,
      live: active == null
          ? null
          : CourtBannerLive(
              subtitle: _summary(active),
              // Tanpa nama: skor menggantikan subjudul (14x). Bernama: nama tetap di baris kecil, skor di samping
              // "Round n" (15w).
              clubs: clubScore == null || active.config.name != null
                  ? null
                  : CourtBannerClubs(
                      club1: clubScore.first.club.name,
                      score: clubScore.scoreLabel,
                      club2: clubScore.second.club.name,
                    ),
              clubsAside: clubScore == null || active.config.name == null
                  ? null
                  : CourtBannerClubsAside(
                      club1: clubScore.first.club.name,
                      score1: clubScore.first.winsLabel,
                      club2: clubScore.second.club.name,
                      score2: clubScore.second.winsLabel,
                    ),
              title: KnockoutBracket.roundTitle(active, active.currentRound),
              progress: active.matches.isEmpty ? 0 : active.playedMatchCount / active.matches.length,
              matches: '${active.playedMatchCount} dari ${active.matches.length} match',
              // Config dioper apa adanya supaya `startIfNeeded` mengenalinya sebagai turnamen yang sama
              // (perbandingannya `identical`) dan tidak menimpa state.
              onContinue: readOnly ? null : () => context.push('/schedule', extra: active.config),
            ),
    );

    final panel = ValueListenableBuilder(
      valueListenable: installMode,
      builder: (context, mode, _) => HomePanel(
        sport: sport,
        onSport: (s) => setState(() => _picked = s),
        onStart: readOnly ? null : () => _start(sport, active),
        rows: [
          if (!readOnly && active == null && last != null && last.config.mode.isEndless)
            MabarRow(
              padded: true,
              leading: const MabarRowIcon(MabarIcons.clockCounterClockwise),
              title: lastScore == null ? _summary(last) : null,
              titleWidget: lastScore == null ? null : _lastClubsTitle(lastScore, _lastSubtitle(last)),
              titleOneLine: true,
              subtitle: _lastSubtitle(last),
              chevron: true,
              onTap: () => _resumeLast(last),
            ),
          // Menggantikan baris pasang: memasang app dari alamat lama hanya menambah data yang tidak ikut pindah.
          if (ref.watch(addressMovedProvider))
            MabarRow(
              padded: true,
              leading: const MabarRowIcon(MabarIcons.link),
              title: 'Match-Set pindah ke app.matchset.id',
              chevron: true,
              onTap: () => openNewAddress(newAddress),
            )
          else if (mode != AppInstallMode.none && !promoted)
            MabarRow(
              padded: true,
              leading: const MabarRowIcon(MabarIcons.deviceMobile),
              title: 'Pasang Match Addict di HP',
              chevron: true,
              onTap: mode == AppInstallMode.prompt ? promptAppInstall : () => showIosInstallSheet(context),
            ),
        ],
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: MabarTheme.statusBarLight,
      child: Scaffold(
        backgroundColor: MabarColors.card,
        body: Column(
          children: [
            // Lapangan mengisi sisa tinggi layar dan menerus 24 pt di bawah sudut bulat panel
            // (`.homepanel { margin-top: -24px }`); panel digambar sesudahnya, jadi di atasnya.
            Expanded(
              child: Stack(
                clipBehavior: Clip.none,
                children: [Positioned(left: 0, right: 0, top: 0, bottom: -MabarRadius.homePanel, child: banner)],
              ),
            ),
            panel,
          ],
        ),
      ),
    );
  }
}
