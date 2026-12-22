import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/core/theme/mabar_theme.dart';
import 'package:match_addict/features/home/app_install.dart';
import 'package:match_addict/features/home/home_screen.dart';
import 'package:match_addict/features/leaderboard/leaderboard_screen.dart';
import 'package:match_addict/features/live/co_host_mode.dart';
import 'package:match_addict/features/live/co_host_session.dart';
import 'package:match_addict/features/live/handover.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/schedule_tag.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/schedule_fixed_screen.dart';
import 'package:match_addict/features/schedule/schedule_mixed_screen.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/in_app_browser.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import '../hifi_golden.dart';
import 'group_playoff_fixture.dart';
import 'schedule_fixture.dart';
import 'screen_harness.dart';

/// Jadwal & Klasemen per peran (CH-9): tag "n co-host" / "Co-host" / "Offline · jam" / versi (24g, 24p, 24ac, 24ad,
/// 24ai), menu co-host (24q, 24av), dialog Keluar & mulai baru (24at, 24au), "Buat R…" menunggu (24u, 24z), halaman
/// penonton setelah dicabut (24ag). Latar frame (isi Jadwal tiap data 19.x) bukan bagian CH-9, jadi golden membandingkan
/// wilayah `.livetag` / menu / dialog / toast saja.
class _NoLive extends LiveHostController {
  @override
  LiveHost? build() => null;
}

class _FixedSession extends LiveSessionController {
  final LiveSession? initial;
  _FixedSession(this.initial);

  @override
  LiveSession? build() => initial;
}

class _FixedCoHostSession extends CoHostSession {
  final CoHostSessionState fixed;
  final LeaveResult leaveResult;
  var leaves = 0;
  _FixedCoHostSession(this.fixed, this.leaveResult);

  @override
  CoHostSessionState build() => fixed;

  @override
  Future<LeaveResult> leave() async {
    leaves++;
    return leaveResult;
  }
}

/// Mutator "Buat round" yang jawabannya disiapkan test.
class _ScriptedNext extends LoadedTournament {
  final Future<CommitResult> Function() script;
  _ScriptedNext(super.active, this.script);

  @override
  Future<CommitResult> generateNextRound() => script();
}

Widget _still(Widget home, List<Override> overrides) => ProviderScope(
  overrides: [hifiTotalPoint, ...overrides],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: MabarTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(padding: hifiSafeArea, viewPadding: hifiSafeArea, disableAnimations: true),
      child: child!,
    ),
    home: home,
  ),
);

void main() {
  final tournament = mixedTournament([mixedR1, mixedR2, mixedR3Done, mixedR4], name: 'Mabar Jumat PB Garuda');
  final ended = ActiveTournament(tournament: tournament.tournament.copyWith(isFinished: true));
  final now = fixtureStart.add(const Duration(minutes: 53));
  const two = [CoHostRef(slot: 1, id: 'a1b2'), CoHostRef(slot: 2, id: 'c3d4')];

  const liveView = SharedSyncView(role: SyncRole.coHost, status: SyncStatus.live);

  List<Override> asHost({List<CoHostRef> slots = const [], SharedSyncView? view, bool promoted = false}) => [
    liveHostProvider.overrideWith(_NoLive.new),
    liveSessionProvider.overrideWith(
      () => _FixedSession(
        slots.isEmpty
            ? null
            : LiveSession(
                tournamentId: tournament.tournament.id,
                code: 'K7M2QX',
                token: 't',
                coHosts: slots,
                promoted: promoted,
              ),
      ),
    ),
    if (view != null) sharedSyncViewProvider.overrideWith((ref) => view),
  ];

  late _FixedCoHostSession fakeSession;
  List<Override> asCoHost({
    SharedSyncView view = liveView,
    CoHostSessionState? session,
    LeaveResult leave = LeaveResult.left,
  }) {
    fakeSession = _FixedCoHostSession(session ?? const CoHostSessionState(CoHostPhase.joined), leave);
    return [
      liveHostProvider.overrideWith(_NoLive.new),
      liveSessionProvider.overrideWith(() => _FixedSession(null)),
      coHostLinkProvider.overrideWithValue((code: 'K7M2QX', token: '4HTW9R')),
      coHostSessionProvider.overrideWith(() => fakeSession),
      sharedSyncViewProvider.overrideWith((ref) => view),
    ];
  }

  Widget schedule(List<Override> role, {ActiveTournament? active, TournamentController Function()? controller}) =>
      _still(CoHostNoticeToast(child: ScheduleMixedScreen(config: tournament.config)), [
        tournamentProvider.overrideWith(controller ?? () => LoadedTournament(active ?? tournament)),
        clockProvider.overrideWithValue(() => now),
        ...role,
      ]);

  Future<void> goldenRegion(
    WidgetTester tester,
    Widget screen,
    String frame,
    Rect region, {
    Future<void> Function(WidgetTester)? act,
    double? maxDiffRatio,
  }) async {
    final diff = await compareWithHifi(tester, screen, frame, region: region, act: act);
    // Wilayah kecil (tag 30 pt) didominasi tepi huruf, jadi selisih antialias bernilai lebih besar per piksel.
    expect(
      diff.ratio,
      lessThanOrEqualTo(maxDiffRatio ?? (region.height < 40 ? 0.04 : 0.02)),
      reason: '$diff — lihat build/hifi_diff/$frame.png',
    );
  }

  Rect tag(String frame) => hifiRect(frame, 'livetag').inflate(2);

  Future<void> openMenu(WidgetTester tester) async => tester.tap(find.bySemanticsLabel('Menu'));

  Future<void> pumpSchedule(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(screen);
    await tester.pumpAndSettle();
  }

  group('tag di app bar', () {
    testWidgets('24g HP host: "1 co-host"; tanpa co-host tidak ada tag (3.10)', (tester) async {
      await goldenRegion(tester, schedule(asHost(slots: const [CoHostRef(slot: 1, id: 'a1b2')])), '24g', tag('24g'));
      expect(find.text('1 co-host'), findsOneWidget);
      await pumpSchedule(tester, schedule(asHost()));
      expect(find.textContaining('co-host'), findsNothing);
    });

    testWidgets('tag "2 co-host" dua slot, ketuk → sheet Co-host', (tester) async {
      await pumpSchedule(tester, schedule(asHost(slots: two)));
      expect(find.text('2 co-host'), findsOneWidget);
      await tester.tap(find.text('2 co-host'));
      await tester.pumpAndSettle();
      expect(find.text('Cabut semua'), findsOneWidget);
    });

    testWidgets('24ad HP host offline: "Offline · 20.29" menggantikan tag', (tester) async {
      final view = SharedSyncView(
        role: SyncRole.host,
        status: SyncStatus.live,
        offline: true,
        lastOk: fixtureStart.add(const Duration(minutes: 89)),
      );
      await goldenRegion(tester, schedule(asHost(slots: two, view: view)), '24ad', tag('24ad'));
      expect(find.text('2 co-host'), findsNothing);
    });

    testWidgets('24p HP co-host: tag "Co-host", tanpa tombol kembali, subjudul olahraga', (tester) async {
      await goldenRegion(tester, schedule(asCoHost()), '24p', tag('24p'));
      expect(find.text('Padel · Americano 21'), findsOneWidget);
      expect(find.bySemanticsLabel('Kembali'), findsNothing);
      expect(find.bySemanticsLabel('Menu'), findsOneWidget);
      expect(find.text('Pemain'), findsNothing); // ikon + angka, bukan teks; aksi tetap seperti host:
      expect(find.bySemanticsLabel(RegExp('^Pemain')), findsOneWidget);
      expect(find.bySemanticsLabel('Klasemen'), findsOneWidget);
    });

    testWidgets('24ac HP co-host offline: "Offline · 20.09"', (tester) async {
      final view = SharedSyncView(
        role: SyncRole.coHost,
        status: SyncStatus.live,
        offline: true,
        lastOk: fixtureStart.add(const Duration(minutes: 69)),
      );
      await goldenRegion(tester, schedule(asCoHost(view: view)), '24ac', tag('24ac'));
      // Aksi tetap ada: baca saja hanya untuk penonton.
      expect(find.bySemanticsLabel('Menu'), findsOneWidget);
    });

    testWidgets('24ai versi app beda: tag fakta versi, baca saja, tanpa ⋯, subjudul olahraga', (tester) async {
      const view = SharedSyncView(role: SyncRole.coHost, status: SyncStatus.versionMismatch, hostApp: '3.11.0');
      await goldenRegion(tester, schedule(asCoHost(view: view)), '24ai', tag('24ai'));
      expect(find.bySemanticsLabel('Menu'), findsNothing);
      expect(find.text('Padel · Americano 21'), findsOneWidget);
      expect(find.text('Isi skor'), findsNothing);
    });

    testWidgets('24ag dicabut: halaman penonton (tag Live, tanpa ⋯ dan Isi skor), subjudul nama, toast', (
      tester,
    ) async {
      const view = SharedSyncView(role: SyncRole.coHost, status: SyncStatus.revoked);
      await goldenRegion(
        tester,
        schedule(
          asCoHost(
            view: view,
            session: const CoHostSessionState(CoHostPhase.joined, notice: CoHostNotice.revoked),
          ),
        ),
        '24ag',
        hifiRect('24ag', 'toast'),
      );
      expect(find.text('Akses co-host dicabut'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);
      expect(find.bySemanticsLabel('Menu'), findsNothing);
      expect(find.text('Isi skor'), findsNothing);
      expect(find.text('Mabar Jumat PB Garuda · Americano 21'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('link mati: toast "PIN salah 5 kali · link mati" (24ao)', (tester) async {
      const view = SharedSyncView(role: SyncRole.coHost, status: SyncStatus.dead);
      await pumpSchedule(tester, schedule(asCoHost(view: view)));
      expect(find.text('PIN salah 5 kali · link mati'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('24aq HP host diakhiri bertag co-host: subjudul tanpa olahraga; tanpa tag tetap 06m', (tester) async {
      await pumpSchedule(tester, schedule(asHost(slots: two), active: ended));
      expect(find.text('Americano 21 · diakhiri'), findsOneWidget);
    });

    testWidgets('HP host diakhiri tanpa co-host: subjudul lengkap (06m)', (tester) async {
      await pumpSchedule(tester, schedule(asHost(), active: ended));
      expect(find.text('Padel · Americano 21 · diakhiri'), findsOneWidget);
    });
  });

  group('menu ⋯ HP co-host', () {
    testWidgets('24q Mixed: Live score, Kelola court, Cara kerja, Keluar & mulai baru, Akhiri; tanpa Co-host', (
      tester,
    ) async {
      await goldenRegion(tester, schedule(asCoHost()), '24q', hifiRect('24q', 'menu'), act: openMenu);
      expect(find.text('Co-host'), findsOneWidget); // hanya tag, bukan item menu
      expect(find.text('Keluar & mulai baru'), findsOneWidget);
    });

    testWidgets('24av diakhiri: Live score, Cara kerja, Keluar & mulai baru; tanpa Akhiri/Kelola court', (
      tester,
    ) async {
      await goldenRegion(
        tester,
        schedule(asCoHost(), active: ended),
        '24av',
        hifiRect('24av', 'menu'),
        act: openMenu,
        maxDiffRatio: _menuCi,
      );
      expect(find.text('Akhiri turnamen'), findsNothing);
      expect(find.text('Kelola court'), findsNothing);
    });

    Widget fixedSchedule(ActiveTournament active, DateTime at, List<Override> role) =>
        _still(CoHostNoticeToast(child: ScheduleFixedScreen(config: active.config)), [
          tournamentProvider.overrideWith(() => LoadedTournament(active)),
          clockProvider.overrideWithValue(() => at),
          ...role,
        ]);

    testWidgets('24w Group - Playoff: Live score, Format playoff, Keluar & mulai baru, Akhiri; tanpa Co-host', (
      tester,
    ) async {
      await goldenRegion(
        tester,
        fixedSchedule(gp23b(), ggAt(180), asCoHost()),
        '24w',
        hifiRect('24w', 'menu'),
        act: openMenu,
        maxDiffRatio: _menuCi,
      );
      for (final item in ['Live score', 'Format playoff', 'Keluar & mulai baru', 'Akhiri turnamen']) {
        expect(find.text(item), findsOneWidget, reason: item);
      }
      expect(find.text('Cara kerja Mixed'), findsNothing);
    });

    testWidgets('24w Fixed tanpa Group - Playoff: Live score, Keluar & mulai baru, Akhiri turnamen', (tester) async {
      await pumpSchedule(tester, fixedSchedule(fixedRunning, fixedStart.add(const Duration(minutes: 45)), asCoHost()));
      await openMenu(tester);
      await tester.pumpAndSettle();
      for (final item in ['Live score', 'Keluar & mulai baru', 'Akhiri turnamen']) {
        expect(find.text(item), findsOneWidget, reason: item);
      }
      expect(find.text('Format playoff'), findsNothing);
      expect(find.text('Co-host'), findsOneWidget, reason: 'hanya tag, bukan item menu');
    });

    testWidgets(
      '24aq HP host diakhiri + 2 co-host: menu Live score, Cara kerja, Co-host 2/2; tanpa Kelola court/Akhiri',
      (tester) async {
        await goldenRegion(
          tester,
          schedule(asHost(slots: two), active: ended),
          '24aq',
          hifiRect('24aq', 'menu'),
          act: openMenu,
        );
        expect(find.text('2/2'), findsOneWidget);
        expect(find.text('Kelola court'), findsNothing);
        expect(find.text('Akhiri turnamen'), findsNothing);
      },
    );

    testWidgets('24af HP host mode sendiri lagi: app bar tanpa tag co-host (3.10)', (tester) async {
      await goldenRegion(tester, schedule(asHost()), '24af', hifiRect('24af', 'appbar'));
      expect(find.textContaining('co-host'), findsNothing);
    });

    testWidgets('HP host tidak punya "Keluar & mulai baru"', (tester) async {
      await pumpSchedule(tester, schedule(asHost()));
      await openMenu(tester);
      await tester.pumpAndSettle();
      expect(find.text('Keluar & mulai baru'), findsNothing);
      expect(find.text('Akhiri turnamen'), findsOneWidget);
    });
  });

  group('Keluar & mulai baru', () {
    Future<void> tapLeave(WidgetTester tester) async {
      await openMenu(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keluar & mulai baru'));
    }

    testWidgets('24at dialog: "Keluar" melepas slot lewat sesi', (tester) async {
      await goldenRegion(tester, schedule(asCoHost()), '24at', hifiRect('24at', 'dialog'), act: tapLeave);
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();
      expect(fakeSession.leaves, 1);
      expect(find.text('Keluar dari turnamen ini?'), findsNothing);
    });

    testWidgets('24au tanpa internet: dialog tertutup, toast, tetap co-host', (tester) async {
      await pumpSchedule(tester, schedule(asCoHost(leave: LeaveResult.offline)));
      await tapLeave(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();
      expect(find.text('Tidak ada internet · belum keluar'), findsOneWidget);
      expect(find.text('Co-host'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('Batal tidak memanggil relay', (tester) async {
      await pumpSchedule(tester, schedule(asCoHost()));
      await tapLeave(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(fakeSession.leaves, 0);
    });
  });

  group('Buat round di mode bersama', () {
    // R4 lengkap supaya "Buat R5" aktif (24t).
    const r4Done = <MatchSpec>[('Indra', 'Citra', 'Joko', 'Hana', 21, 15), ('Andi', 'Fajar', 'Budi', 'Gina', 21, 12)];
    final complete = mixedTournament([mixedR1, mixedR2, mixedR3Done, r4Done], name: 'Mabar Jumat PB Garuda');

    testWidgets('24u menunggu relay: "Membuat R5…", tombol tidak menerima ketukan; diterima → kembali', (tester) async {
      final gate = Completer<CommitResult>();
      var calls = 0;
      await pumpSchedule(
        tester,
        schedule(
          asCoHost(),
          controller: () => _ScriptedNext(complete, () {
            calls++;
            return gate.future;
          }),
        ),
      );
      await tester.tap(find.text('Buat R5'));
      await tester.pump();
      expect(find.text('Membuat R5…'), findsOneWidget);
      await tester.tap(find.text('Membuat R5…'));
      await tester.pump();
      expect(calls, 1);
      gate.complete(CommitResult.saved);
      await tester.pumpAndSettle();
      expect(find.text('Membuat R5…'), findsNothing);
    });

    testWidgets('24z bentrok: toast "R5 sudah dibuat di HP lain"', (tester) async {
      await pumpSchedule(
        tester,
        schedule(
          asCoHost(),
          controller: () => _ScriptedNext(complete, () => Future.value(const CommitResult.stale(RoundExists(5)))),
        ),
      );
      await tester.tap(find.text('Buat R5'));
      await tester.pumpAndSettle();
      expect(find.text('R5 sudah dibuat di HP lain'), findsOneWidget);
      expect(find.text('Buat R5'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('24z tanpa internet: toast, tombol kembali "Buat R5"', (tester) async {
      await pumpSchedule(
        tester,
        schedule(asCoHost(), controller: () => _ScriptedNext(complete, () => Future.value(CommitResult.offline))),
      );
      await tester.tap(find.text('Buat R5'));
      await tester.pumpAndSettle();
      expect(find.text('Tidak ada internet · belum tersimpan'), findsOneWidget);
      expect(find.text('Buat R5'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('Klasemen per peran', () {
    Widget board(List<Override> role) => _still(const LeaderboardScreen(), [
      tournamentProvider.overrideWith(() => LoadedTournament(tournament)),
      clockProvider.overrideWithValue(() => now),
      ...role,
    ]);

    testWidgets('HP co-host: Bagikan poster tampil (keputusan 169)', (tester) async {
      await pumpSchedule(tester, board(asCoHost()));
      expect(find.text('Bagikan'), findsOneWidget);
    });

    testWidgets('HP host: Bagikan tampil', (tester) async {
      await pumpSchedule(tester, board(asHost()));
      expect(find.text('Bagikan'), findsOneWidget);
    });

    testWidgets('co-host yang dicabut jadi penonton: tanpa Bagikan', (tester) async {
      const view = SharedSyncView(role: SyncRole.coHost, status: SyncStatus.revoked);
      await pumpSchedule(tester, board(asCoHost(view: view)));
      expect(find.text('Bagikan'), findsNothing);
    });
  });

  group('Beranda: klaim serah tertunda = baca saja', () {
    Widget home({required bool pending, bool withActive = true}) {
      final store = TournamentStore.memory();
      if (withActive) store.saveActive(tournament);
      return _still(const HomeScreen(), [
        tournamentStoreProvider.overrideWithValue(store),
        lastFinishedProvider.overrideWith((ref) => null),
        appInstallModeProvider.overrideWithValue(ValueNotifier(AppInstallMode.none) as ValueListenable<AppInstallMode>),
        if (pending) claimPendingProvider.overrideWithValue(true),
      ]);
    }

    testWidgets('tertunda: tanpa Mulai turnamen dan Lanjutkan', (tester) async {
      await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
      await pumpSchedule(tester, home(pending: true));
      expect(find.text('Mulai turnamen Padel'), findsNothing);
      expect(find.text('Lanjutkan'), findsNothing);
    });

    testWidgets('tidak tertunda: keduanya ada', (tester) async {
      await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
      await pumpSchedule(tester, home(pending: false));
      expect(find.text('Mulai turnamen Padel'), findsOneWidget);
      expect(find.text('Lanjutkan'), findsOneWidget);
    });
  });

  // "Buka di browser" (CH-16, logic.md 22.8b): toast host baru hasil serah di browser dalam-app (24be). Latar Jadwal
  // bukan bagian CH-16, jadi golden membandingkan wilayah `.toast` saja (pola 24ag).
  group('24be Buka di browser', () {
    final opened = <String>[];
    setUp(opened.clear);

    List<Override> promoted(InAppBrowser browser) => [
      ...asHost(slots: const [CoHostRef(slot: 2, id: 'c3d4')], promoted: true),
      coHostPromotedProvider.overrideWith((ref) => true),
      inAppBrowserProvider.overrideWithValue(browser),
      openExternalProvider.overrideWithValue(opened.add),
    ];

    testWidgets('24be WebView Android: toast "Sekarang host turnamen ini" + "Buka di browser" saat Jadwal dibuka', (
      tester,
    ) async {
      await goldenRegion(tester, schedule(promoted(InAppBrowser.androidInstagram)), '24be', hifiRect('24be', 'toast'));
      expect(find.text('Sekarang host turnamen ini'), findsOneWidget);
      expect(find.text('Buka di browser'), findsOneWidget);
      expect(find.textContaining('#/host/'), findsNothing, reason: 'link tidak pernah ditampilkan');
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Buka di browser'), findsOneWidget, reason: 'toast bertombol tampil 8 detik');
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Buka di browser'), findsNothing);
    });

    testWidgets('toast bertombol hilang saat Jadwal ditinggalkan', (tester) async {
      await pumpSchedule(tester, schedule(promoted(InAppBrowser.androidInstagram)));
      expect(find.text('Buka di browser'), findsOneWidget);
      await pumpSchedule(tester, const SizedBox());
      expect(find.text('Buka di browser'), findsNothing);
      await tester.pump(const Duration(seconds: 9));
    });

    testWidgets('22.8b ketuk "Buka di browser" → intent:// dengan #/host/KODE-H, toast hilang', (tester) async {
      await pumpSchedule(tester, schedule(promoted(InAppBrowser.androidInstagram)));
      expect(opened, isEmpty, reason: 'link baru dibuat saat diketuk');
      await tester.tap(find.text('Buka di browser'));
      await tester.pump();
      expect(opened, ['intent://asepsugi.github.io/match-addict/#/host/K7M2QX-t#Intent;scheme=https;end']);
      expect(find.text('Sekarang host turnamen ini'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('keputusan 179/180: muncul lagi tiap Jadwal dibuka; iPhone, WebView lain, browser biasa tanpa toast', (
      tester,
    ) async {
      await pumpSchedule(tester, schedule(promoted(InAppBrowser.androidInstagram)));
      expect(find.text('Buka di browser'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await pumpSchedule(tester, const SizedBox());
      await pumpSchedule(tester, schedule(promoted(InAppBrowser.androidInstagram)));
      expect(find.text('Buka di browser'), findsOneWidget, reason: 'Jadwal dibuka lagi');
      await tester.pump(const Duration(seconds: 3));
      for (final browser in [InAppBrowser.ios, InAppBrowser.android, InAppBrowser.none]) {
        await pumpSchedule(tester, const SizedBox());
        await pumpSchedule(tester, schedule(promoted(browser)));
        expect(find.text('Sekarang host turnamen ini'), findsNothing, reason: browser.name);
      }
    });

    testWidgets('host biasa (bukan hasil serah) di WebView Android: tanpa toast', (tester) async {
      await pumpSchedule(
        tester,
        schedule([
          ...asHost(slots: const [CoHostRef(slot: 2, id: 'c3d4')]),
          inAppBrowserProvider.overrideWithValue(InAppBrowser.androidInstagram),
        ]),
      );
      expect(find.text('Sekarang host turnamen ini'), findsNothing);
    });

    testWidgets('klaim selesai: toast 24bb tanpa tombol di browser biasa / iPhone, dengan tombol di WebView Android', (
      tester,
    ) async {
      for (final (browser, button) in [
        (InAppBrowser.none, false),
        (InAppBrowser.ios, false),
        (InAppBrowser.androidInstagram, true),
      ]) {
        await pumpSchedule(tester, const SizedBox());
        // Sebelum klaim: belum dipromosikan, tidak ada toast.
        await pumpSchedule(
          tester,
          schedule([
            ...asHost(slots: const [CoHostRef(slot: 2, id: 'c3d4')]),
            inAppBrowserProvider.overrideWithValue(browser),
            openExternalProvider.overrideWithValue(opened.add),
          ]),
        );
        expect(find.text('Sekarang host turnamen ini'), findsNothing);
        final c = ProviderScope.containerOf(tester.element(find.byType(ScheduleMixedScreen)));
        c.read(coHostPromotedProvider.notifier).state = true;
        c.read(liveSessionProvider.notifier).set(c.read(liveSessionProvider)!.copyWith(promoted: true));
        c.read(claimedNoticeProvider.notifier).state++;
        await tester.pump();
        expect(find.text('Sekarang host turnamen ini'), findsOneWidget, reason: browser.name);
        expect(find.text('Buka di browser'), button ? findsOneWidget : findsNothing, reason: browser.name);
        await tester.pump(const Duration(seconds: 3));
      }
    });
  });
}

/// Menu ⋯ 24av/24w: selisih hanya tepi antialias ikon + garis menu; lokal ±1,5%, Linux CI ±2,3% (rilis 3.11.0).
const _menuCi = 0.03;
