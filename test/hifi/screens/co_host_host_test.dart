import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/core/theme/mabar_theme.dart';
import 'package:match_addict/core/widgets/mabar_layers.dart';
import 'package:match_addict/core/widgets/qr_code.dart';
import 'package:match_addict/features/home/app_install.dart';
import 'package:match_addict/features/home/home_screen.dart';
import 'package:match_addict/features/home/start_new_dialog.dart';
import 'package:match_addict/features/live/capabilities.dart';
import 'package:match_addict/features/live/co_host_mode.dart';
import 'package:match_addict/features/live/co_host_sheet.dart';
import 'package:match_addict/features/live/handover.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/live_score.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/schedule_mixed_screen.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import '../hifi_golden.dart';
import 'schedule_fixture.dart';
import 'screen_harness.dart';

/// HP host dengan co-host (CH-8): menu, dialog undang, sheet undangan + sheet Co-host, dialog cabut, dialog serah,
/// toast. Latar frame (Jadwal R3/R4 dengan tag "n co-host") milik CH-9, jadi golden membandingkan **wilayah lapisan**
/// (menu / sheet / dialog / toast) saja; wilayah dibaca dari `design/spec/rects.json`.
class _FakeLiveHost extends LiveHostController {
  final LiveHost? live;
  CoHostInviteResult? invite;
  CoHostRevokeStatus revokeOne;
  final revoked = <int>[];
  var offlineRevokes = 0;
  var invites = 0;

  _FakeLiveHost(
    this.live, {
    this.invite,
    this.revokeOne = CoHostRevokeStatus.done,
  });

  @override
  LiveHost? build() => live;

  @override
  Future<CoHostInviteResult> inviteCoHost() async {
    invites++;
    return invite!;
  }

  @override
  Future<CoHostRevokeStatus> revokeCoHost(int slot) async {
    revoked.add(slot);
    return revokeOne;
  }

  @override
  Future<CoHostRevokeStatus> revokeAllCoHosts() async => CoHostRevokeStatus.done;

  @override
  void revokeAllOffline() => offlineRevokes++;
}

class _FixedSession extends LiveSessionController {
  final LiveSession? initial;
  _FixedSession(this.initial);

  @override
  LiveSession? build() => initial;

  @override
  void set(LiveSession? session) => state = session;
}

class _FakeHandover extends HandoverController {
  List<HandoverRow>? rowsValue;
  HandoverResult result;
  Completer<HandoverResult>? gate;
  final handed = <int>[];

  _FakeHandover(this.rowsValue, {this.result = HandoverResult.handedOver, this.gate});

  @override
  int? build() => null;

  @override
  List<HandoverRow>? rows() => rowsValue;

  @override
  Future<HandoverResult> handOver(int slot) {
    handed.add(slot);
    return gate?.future ?? Future.value(result);
  }
}

class _Session extends LiveSessionController {
  final LiveSession? initial;
  _Session(this.initial);

  @override
  LiveSession? build() => initial;
}

/// [hifiScreen] dengan animasi dimatikan (bola "Menyerahkan…" tidak berputar, `pumpAndSettle` selesai).
Widget _still(Widget home, List<Override> overrides) => ProviderScope(
  overrides: [hifiTotalPoint, ...overrides],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: MabarTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(padding: hifiSafeArea, viewPadding: hifiSafeArea, disableAnimations: true),
      child: child!,
    ),
    home: home,
  ),
);

void main() {
  final host = mixedTournament([mixedR1, mixedR2, mixedR3Done, mixedR4], name: 'Mabar Jumat PB Garuda');
  final hostNow = fixtureStart.add(const Duration(minutes: 53));
  final sent = LiveHost(code: 'K7M2QX', sentAt: hostNow);

  LiveSession session(List<CoHostRef> slots) =>
      LiveSession(tournamentId: host.tournament.id, code: 'K7M2QX', token: 't', coHosts: slots);
  const one = [CoHostRef(slot: 1, id: 'a1b2')];
  const two = [CoHostRef(slot: 1, id: 'a1b2'), CoHostRef(slot: 2, id: 'c3d4')];

  // Latar Jadwal Mixed host (dasar 24a–24ae) dengan sesi live dan co-host yang diatur test.
  Widget schedule({
    LiveHost? live,
    List<CoHostRef> slots = const [],
    _FakeLiveHost? fake,
    SharedSyncView? view,
    ActiveTournament? tournament,
    List<Override> extra = const [],
  }) => _still(ScheduleMixedScreen(config: host.config), [
    tournamentProvider.overrideWith(() => LoadedTournament(tournament ?? host)),
    clockProvider.overrideWithValue(() => hostNow),
    liveHostProvider.overrideWith(() => fake ?? _FakeLiveHost(live)),
    liveSessionProvider.overrideWith(() => _FixedSession(live == null && slots.isEmpty ? null : session(slots))),
    if (view != null) sharedSyncViewProvider.overrideWith((ref) => view),
    ...extra,
  ]);

  BuildContext screen(WidgetTester tester) => tester.element(find.byType(ScheduleMixedScreen));

  Future<void> golden(
    WidgetTester tester,
    Widget screen,
    String frame,
    Rect region, {
    required Future<void> Function(WidgetTester) act,
  }) async {
    final diff = await compareWithHifi(tester, screen, frame, region: region, act: act);
    expect(diff.ratio, lessThanOrEqualTo(0.02), reason: '$diff — lihat build/hifi_diff/$frame.png');
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Menu'));
  }

  Future<void> openCoHost(WidgetTester tester) async {
    unawaited(showCoHostSheet(screen(tester)));
  }

  // --- Menu ⋯ -----------------------------------------------------------------------------------------------

  testWidgets('24a menu ⋯: Co-host tanpa angka di bawah Live score', (tester) async {
    await golden(tester, schedule(live: sent), '24a', hifiRect('24a', 'menu'), act: openMenu);
    expect(find.text('Co-host'), findsOneWidget);
  });

  testWidgets('24h menu ⋯: 1/2', (tester) async {
    await golden(tester, schedule(live: sent, slots: one), '24h', hifiRect('24h', 'menu'), act: openMenu);
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('menu: tanpa item Co-host di HP co-host, dan setelah diakhiri tanpa co-host (U-CH17)', (tester) async {
    await tester.pumpWidget(schedule(live: sent, extra: [capabilitiesProvider.overrideWithValue(Capabilities.coHost)]));
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.pumpAndSettle();
    expect(find.text('Live score'), findsOneWidget);
    expect(find.text('Co-host'), findsNothing);
  });

  testWidgets('menu: diakhiri + slot terisi → item tetap; slot kosong → hilang', (tester) async {
    final ended = ActiveTournament(tournament: host.tournament.copyWith(isFinished: true));
    await tester.pumpWidget(schedule(live: sent, slots: const [CoHostRef(slot: 1, id: 'a1b2', dead: true)], tournament: ended));
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.pumpAndSettle();
    expect(find.text('Co-host'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('menu: diakhiri tanpa co-host → tanpa item', (tester) async {
    final ended = ActiveTournament(tournament: host.tournament.copyWith(isFinished: true));
    await tester.pumpWidget(schedule(live: sent, tournament: ended));
    await tester.pumpAndSettle();
    await openMenu(tester);
    await tester.pumpAndSettle();
    expect(find.text('Co-host'), findsNothing);
  });

  // --- Dialog undang + toast ------------------------------------------------------------------------------

  testWidgets('24b dialog undang, live belum menyala', (tester) async {
    await golden(tester, schedule(), '24b', hifiRect('24b', 'dialog'), act: openCoHost);
    expect(find.textContaining('Live score ikut menyala.'), findsOneWidget);
  });

  testWidgets('24c dialog undang, live sudah menyala', (tester) async {
    await golden(tester, schedule(live: sent), '24c', hifiRect('24c', 'dialog'), act: openCoHost);
    expect(find.textContaining('Live score ikut menyala.'), findsNothing);
    expect(find.text('Siapa pun yang punya link dan PIN co-host bisa mengubah turnamen ini.'), findsOneWidget);
  });

  Future<void> tapUndang(WidgetTester tester) async {
    await openCoHost(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undang'));
  }

  testWidgets('24d undang gagal tanpa internet: toast, tidak ada sheet', (tester) async {
    final fake = _FakeLiveHost(null, invite: const CoHostInviteResult(CoHostInviteStatus.offline));
    await golden(tester, schedule(fake: fake), '24d', hifiRect('24d', 'toast'), act: tapUndang);
    expect(find.text('Tidak ada internet · co-host belum diundang'), findsOneWidget);
    expect(find.byType(CoHostInviteSheet), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('24e undang gagal data terlalu besar: toast', (tester) async {
    final fake = _FakeLiveHost(null, invite: const CoHostInviteResult(CoHostInviteStatus.tooLarge));
    await golden(tester, schedule(fake: fake), '24e', hifiRect('24e', 'toast'), act: tapUndang);
    expect(find.text('Data terlalu besar · co-host belum diundang'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('dialog undang modal: tombol mati dan tidak tertutup selama hasil belum datang', (tester) async {
    final gate = Completer<CoHostInviteResult>();
    final fake = _GatedInvite(gate);
    await tester.pumpWidget(schedule(fake: fake));
    await tester.pumpAndSettle();
    await openCoHost(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undang'));
    await tester.pump();
    await tester.tap(find.text('Undang')); // ketuk ganda
    await tester.tap(find.text('Batal'));
    await tester.tapAt(const Offset(5, 5)); // scrim
    await tester.pumpAndSettle();
    expect(find.text('Undang co-host?'), findsOneWidget);
    expect(fake.invites, 1);
    gate.complete(const CoHostInviteResult(CoHostInviteStatus.offline));
    await tester.pumpAndSettle();
    expect(find.text('Undang co-host?'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  // --- Sheet undangan 24f ---------------------------------------------------------------------------------

  const link = 'https://asepsugi.github.io/match-addict/#/co/K7M2QX-4HTW9R';
  final invited = CoHostInviteResult(
    CoHostInviteStatus.invited,
    code: 'K7M2QX',
    invite: const CoHostInvite(slot: 1, token: '4HTW9R', pin: '4831'),
  );
  Widget inviteScreen() => schedule(fake: _FakeLiveHost(null, invite: invited));

  Future<void> openInvite(WidgetTester tester) async {
    await tapUndang(tester);
    await tester.pumpAndSettle();
  }

  // `.qrbox` (231 × 231) tidak ada di rects.json: bawahnya = atas `.group` − 16 (jarak) − 44 (PIN) − 16.
  Rect qrBox() {
    final bottom = hifiRect('24f', 'group').top - 16 - 44 - 16;
    return Rect.fromLTWH(80, bottom - 231, 231, 231);
  }

  // QR sengaja di luar perbandingan (frame memakai pola contoh, bukan token asli): atas dan bawah `.qrbox`.
  testWidgets('24f sheet undangan: bagian atas QR (judul)', (tester) async {
    final qr = qrBox();
    final sheet = hifiRect('24f', 'sheet');
    await golden(
      tester,
      inviteScreen(),
      '24f',
      Rect.fromLTRB(0, sheet.top, 390, qr.top),
      act: openInvite,
    );
  });

  testWidgets('24f sheet undangan: PIN, link, Bagikan link', (tester) async {
    final qr = qrBox();
    await golden(tester, inviteScreen(), '24f', Rect.fromLTRB(0, qr.bottom, 390, 844), act: openInvite);
  });

  testWidgets('24f isi QR = link co-host; PIN tidak ada di QR maupun di baris link (AC-CH20)', (tester) async {
    await tester.pumpWidget(inviteScreen());
    await tester.pumpAndSettle();
    await openInvite(tester);
    final qr = tester.widget<MabarQrCode>(find.byType(MabarQrCode));
    expect(qr.data, link);
    expect(qr.data, isNot(contains('4831')));
    expect(find.text('4831'), findsOneWidget); // hanya sebagai PIN besar
    expect(find.textContaining('#/co/K7M2QX-4HTW9R'), findsOneWidget);
    expect(find.textContaining('4831', findRichText: true).evaluate().length, 1);
  });

  testWidgets('Bagikan link membagikan link saja, tanpa PIN', (tester) async {
    final shared = <Object?>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shared.add(call.arguments);
        return 'dev.fluttercommunity.plus/share/unavailable';
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      ),
    );
    await tester.pumpWidget(inviteScreen());
    await tester.pumpAndSettle();
    await openInvite(tester);
    await tester.tap(find.text('Bagikan link'));
    await tester.pumpAndSettle();
    expect(shared, hasLength(1));
    final args = shared.single! as Map;
    expect(args['text'], link);
    expect('${args.values}', isNot(contains('4831')));
  });

  // --- Sheet Co-host ---------------------------------------------------------------------------------------

  testWidgets('24i sheet Co-host, 1 co-host', (tester) async {
    await golden(tester, schedule(live: sent, slots: one), '24i', hifiRect('24i', 'sheet'), act: openCoHost);
    expect(find.text('Undang co-host'), findsOneWidget);
  });

  testWidgets('24j sheet Co-host penuh: Undang mati dengan alasan', (tester) async {
    await golden(tester, schedule(live: sent, slots: two), '24j', hifiRect('24j', 'sheet'), act: openCoHost);
    expect(find.text('· maks 2'), findsOneWidget);
  });

  testWidgets('24ap link mati tetap jadi baris dan memenuhi slot', (tester) async {
    const dead = [CoHostRef(slot: 1, id: 'a1b2', dead: true), CoHostRef(slot: 2, id: 'c3d4')];
    await golden(tester, schedule(live: sent, slots: dead), '24ap', hifiRect('24ap', 'sheet'), act: openCoHost);
    expect(find.text('Link mati · PIN salah 5 kali'), findsOneWidget);
  });

  testWidgets('24ar diakhiri: sheet tanpa Undang co-host', (tester) async {
    final ended = ActiveTournament(tournament: host.tournament.copyWith(isFinished: true));
    await golden(
      tester,
      schedule(live: sent, slots: two, tournament: ended),
      '24ar',
      hifiRect('24ar', 'sheet'),
      act: openCoHost,
    );
    expect(find.text('Undang co-host'), findsNothing);
    expect(find.text('Cabut semua'), findsOneWidget);
  });

  // --- Cabut -----------------------------------------------------------------------------------------------

  testWidgets('24k dialog cabut Co-host 2', (tester) async {
    await golden(
      tester,
      schedule(live: sent, slots: two),
      '24k',
      hifiRect('24k', 'dialog'),
      act: (tester) async {
        await openCoHost(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabut').last);
      },
    );
  });

  testWidgets('24l dialog cabut semua, online', (tester) async {
    await golden(
      tester,
      schedule(live: sent, slots: two),
      '24l',
      hifiRect('24l', 'dialog'),
      act: (tester) async {
        await openCoHost(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabut semua'));
      },
    );
  });

  testWidgets('24ae dialog cabut semua, tanpa internet: langsung mode sendiri', (tester) async {
    final fake = _FakeLiveHost(sent);
    await golden(
      tester,
      schedule(
        fake: fake,
        slots: two,
        view: SharedSyncView(
          role: SyncRole.host,
          status: SyncStatus.live,
          offline: true,
          lastOk: fixtureStart.add(const Duration(minutes: 89)),
        ),
      ),
      '24ae',
      hifiRect('24ae', 'dialog'),
      act: (tester) async {
        await openCoHost(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabut semua'));
      },
    );
    await tester.tap(find.descendant(of: find.byType(MabarConfirmDialog), matching: find.text('Cabut')));
    await tester.pumpAndSettle();
    expect(fake.offlineRevokes, 1);
  });

  testWidgets('24m cabut gagal tanpa internet: dialog dan sheet tertutup, toast', (tester) async {
    final fake = _FakeLiveHost(sent, revokeOne: CoHostRevokeStatus.offline);
    await golden(
      tester,
      schedule(fake: fake, slots: two),
      '24m',
      hifiRect('24m', 'toast'),
      act: (tester) async {
        await openCoHost(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabut').last);
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(MabarConfirmDialog), matching: find.text('Cabut')));
      },
    );
    expect(fake.revoked, [2]);
    expect(find.byType(CoHostSheet), findsNothing);
    expect(find.text('Tidak ada internet · co-host belum dicabut'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('cabut berhasil: sheet tetap terbuka selama masih ada slot, tertutup saat kosong', (tester) async {
    final fake = _FakeLiveHost(sent);
    await tester.pumpWidget(schedule(fake: fake, slots: one));
    await tester.pumpAndSettle();
    await openCoHost(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cabut').last);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(MabarConfirmDialog), matching: find.text('Cabut')));
    await tester.pumpAndSettle();
    expect(fake.revoked, [1]);
    // Daftar slot berubah lewat sync di app; di sini kosongkan sesinya seperti jawaban R10.
    ProviderScope.containerOf(screen(tester)).read(liveSessionProvider.notifier).set(session(const []));
    await tester.pumpAndSettle();
    expect(find.byType(CoHostSheet), findsNothing);
  });

  // --- Hentikan live dengan co-host / sheet Live score co-host ----------------------------------------------

  final sentAt2001 = LiveHost(code: 'K7M2QX', sentAt: fixtureStart.add(const Duration(minutes: 61)));

  Future<void> openLiveSheet(WidgetTester tester) async {
    unawaited(showMabarSheetRoute<void>(screen(tester), builder: (_) => const LiveScoreSheet()));
  }

  testWidgets('24n dialog hentikan live: Co-host ikut dicabut', (tester) async {
    await golden(
      tester,
      schedule(live: sentAt2001, slots: two),
      '24n',
      hifiRect('24n', 'dialog'),
      act: (tester) async {
        await openLiveSheet(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hentikan'));
      },
    );
    expect(find.text('Link tidak bisa dibuka lagi. Co-host ikut dicabut.'), findsOneWidget);
  });

  testWidgets('12e tanpa co-host tetap tanpa kalimat kedua', (tester) async {
    await tester.pumpWidget(schedule(live: sentAt2001));
    await tester.pumpAndSettle();
    await openLiveSheet(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hentikan'));
    await tester.pumpAndSettle();
    expect(find.text('Link tidak bisa dibuka lagi.'), findsOneWidget);
  });

  testWidgets('24r sheet Live score di HP co-host: tanpa Hentikan', (tester) async {
    final info = (code: 'K7M2QX', sentAt: fixtureStart.add(const Duration(minutes: 48)), waiting: false);
    await golden(
      tester,
      _still(ScheduleMixedScreen(config: host.config), [
        tournamentProvider.overrideWith(() => LoadedTournament(host)),
        clockProvider.overrideWithValue(() => hostNow),
        capabilitiesProvider.overrideWithValue(Capabilities.coHost),
        liveScoreInfoProvider.overrideWithValue(info),
      ]),
      '24r',
      hifiRect('24r', 'sheet'),
      act: (tester) async {
        await openLiveSheet(tester);
      },
    );
    expect(find.text('Hentikan'), findsNothing);
    expect(find.text('Bagikan link'), findsOneWidget);
  });

  // --- Beranda: mulai turnamen baru, serah, toast ----------------------------------------------------------

  final named = mixedTournament([mixedR1, mixedR2, mixedR3Done, mixedR4], name: 'Mabar Jumat PB Garuda');

  Widget home({
    ActiveTournament? active,
    List<HandoverRow>? rows,
    HandoverResult result = HandoverResult.handedOver,
    Completer<HandoverResult>? gate,
    _FakeHandover? fake,
    bool promoted = false,
    AppInstallMode install = AppInstallMode.none,
  }) {
    final store = TournamentStore.memory();
    if (active != null) store.saveActive(active);
    return _still(const HomeScreen(), [
      tournamentStoreProvider.overrideWithValue(store),
      lastFinishedProvider.overrideWith((ref) => null),
      appInstallModeProvider.overrideWithValue(ValueNotifier(install) as ValueListenable<AppInstallMode>),
      handoverProvider.overrideWith(() => fake ?? _FakeHandover(rows, result: result, gate: gate)),
      if (promoted) coHostPromotedProvider.overrideWith((ref) => true),
    ]);
  }

  Future<void> startNew(WidgetTester tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await tester.tap(find.text('Mulai turnamen Padel'));
  }

  const rows = [HandoverRow(slot: 1, id: 'a1b2'), HandoverRow(slot: 2, id: 'c3d4')];
  const rowsOneDead = [
    HandoverRow(slot: 1, id: 'a1b2'),
    HandoverRow(slot: 2, id: 'c3d4', disabledReason: HandoverRules.activeReason),
  ];

  testWidgets('24o dialog mulai baru, tanpa co-host yang bisa ditunjuk: Co-host ikut dicabut', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(tester, home(active: named, rows: const []), '24o', hifiRect('24o', 'dialog'), act: startNew);
    expect(find.textContaining('Co-host ikut dicabut.'), findsOneWidget);
  });

  testWidgets('01h tanpa co-host: dialog lama tanpa daftar serah', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await tester.pumpWidget(home(active: named));
    await tester.pumpAndSettle();
    await startNew(tester);
    await tester.pumpAndSettle();
    expect(find.text('Serahkan ke'), findsNothing);
    expect(find.textContaining('Co-host ikut dicabut.'), findsNothing);
  });

  testWidgets('24aw dialog serah: tanpa pilihan, dua baris', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(tester, home(active: named, rows: rows), '24aw', hifiRect('24aw', 'dialog'), act: startNew);
  });

  testWidgets('24aw serah ditawarkan dari slot terakhir setelah close() (22.8a), live masih milik turnamen itu', (
    tester,
  ) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    final ended = mixedTournament(
      [mixedR1, mixedR2, mixedR3Done, mixedR4],
      name: 'Mabar Jumat PB Garuda',
      finished: true,
    );
    await tester.pumpWidget(
      _still(const HomeScreen(), [
        tournamentStoreProvider.overrideWithValue(TournamentStore.memory()),
        // Slot aktif kosong: `close()` sudah memindahkan turnamen ke "terakhir"; live-nya masih punya co-host.
        lastFinishedProvider.overrideWith((ref) => ended),
        liveSessionProvider.overrideWith(
          () => _Session(LiveSession(tournamentId: ended.tournament.id, code: 'K7M2QX', token: 'a' * 64)),
        ),
        appInstallModeProvider.overrideWithValue(ValueNotifier(AppInstallMode.none) as ValueListenable<AppInstallMode>),
        handoverProvider.overrideWith(() => _FakeHandover(rows)),
      ]),
    );
    await tester.pumpAndSettle();
    await startNew(tester);
    await tester.pumpAndSettle();
    expect(find.text('Serahkan ke'), findsOneWidget);
    expect(find.text('Co-host 1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('24ax Co-host 1 terpilih, Co-host 2 mati; ketuk lagi = lepas pilihan', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(
      tester,
      home(active: named, rows: rowsOneDead),
      '24ax',
      hifiRect('24ax', 'dialog'),
      act: (tester) async {
        await startNew(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Co-host 1'));
      },
    );
    expect(find.text('Ada turnamen aktif'), findsOneWidget);
    await tester.tap(find.text('Co-host 2')); // mati: tidak bisa dipilih
    await tester.tap(find.text('Co-host 1')); // lepas
    await tester.pumpAndSettle();
    final sel = tester.widgetList<MabarOption>(find.byType(MabarOption)).map((o) => o.selected);
    expect(sel, [false, false]);
  });

  testWidgets('24ay menyerahkan: dialog tetap terbuka, Batal hilang, daftar tidak bisa diketuk', (tester) async {
    final gate = Completer<HandoverResult>();
    final fake = _FakeHandover(rowsOneDead, gate: gate);
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(
      tester,
      home(active: named, fake: fake),
      '24ay',
      hifiRect('24ay', 'dialog'),
      act: (tester) async {
        await startNew(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Co-host 1'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus & mulai baru'));
      },
    );
    expect(find.text('Menyerahkan…'), findsOneWidget);
    expect(find.text('Batal'), findsNothing);
    await tester.tap(find.text('Co-host 2'));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.text('Menyerahkan…'), findsOneWidget);
    expect(fake.handed, [1]);
    gate.complete(HandoverResult.notConnected);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('24az serah gagal tidak terhubung: toast, dialog kembali dengan pilihan sama', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(
      tester,
      home(active: named, rows: rowsOneDead, result: HandoverResult.notConnected),
      '24az',
      hifiRect('24az', 'toast'),
      act: (tester) async {
        await startNew(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Co-host 1'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus & mulai baru'));
        await tester.pumpAndSettle();
      },
    );
    expect(find.text('Co-host 1 tidak terhubung · belum diserahkan'), findsOneWidget);
    expect(find.text('Batal'), findsOneWidget);
    expect(tester.widget<MabarOption>(find.byType(MabarOption).first).selected, isTrue);
    await tester.pump(const Duration(seconds: 3));
  });

  test('teks toast serah gagal per hasil', () {
    expect(handoverFailure(HandoverResult.active, 1)?.text, 'Co-host 1 punya turnamen aktif · belum diserahkan');
    expect(handoverFailure(HandoverResult.invalid, 2)?.text, 'Co-host 2 tidak bisa menerima · belum diserahkan');
    expect(handoverFailure(HandoverResult.offline, 1)?.text, 'Tidak ada internet · belum diserahkan');
    expect(handoverFailure(HandoverResult.stale, 1)?.text, 'Data diperbarui · ulangi');
    expect(handoverFailure(HandoverResult.handedOver, 1)?.text, isNull);
    expect(handoverFailure(HandoverResult.busy, 1)?.text, isNull);
  });

  testWidgets('24ba toast "Diserahkan ke Co-host 1" dari pelepasan', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(
      tester,
      home(),
      '24ba',
      hifiRect('24ba', 'toast'),
      act: (tester) async {
        ProviderScope.containerOf(tester.element(find.byType(HomeScreen))).read(handedOverNoticeProvider.notifier).state =
            const HandedOverNotice(1);
        await tester.pump();
      },
    );
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('24as toast "Co-host dicabut · perubahan tidak sah"', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(
      tester,
      home(),
      '24as',
      hifiRect('24as', 'toast'),
      act: (tester) async {
        ProviderScope.containerOf(tester.element(find.byType(HomeScreen))).read(invalidDataNoticeProvider.notifier).state = 1;
        await tester.pump();
      },
    );
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('24bd Beranda host baru: baris Pasang disembunyikan selama memegang turnamen hasil serah', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await golden(
      tester,
      home(active: named, promoted: true, install: AppInstallMode.prompt),
      '24bd',
      hifiRect('24bd', 'homepanel'),
      act: (tester) async {},
    );
    expect(find.text('Pasang Match Addict di HP'), findsNothing);
  });

  testWidgets('baris Pasang tampil lagi kalau bukan hasil serah', (tester) async {
    await precacheHifiAssets(tester, [SportType.tennis.assetPath, SportType.padel.assetPath]);
    await tester.pumpWidget(home(active: named, install: AppInstallMode.prompt));
    await tester.pumpAndSettle();
    expect(find.text('Pasang Match Addict di HP'), findsOneWidget);
  });
}

class _GatedInvite extends _FakeLiveHost {
  final Completer<CoHostInviteResult> gate;
  _GatedInvite(this.gate) : super(null);

  @override
  Future<CoHostInviteResult> inviteCoHost() {
    invites++;
    return gate.future;
  }
}
