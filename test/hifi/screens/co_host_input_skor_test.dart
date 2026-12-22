import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:match_addict/core/theme/mabar_icons.dart';
import 'package:match_addict/core/theme/mabar_theme.dart';
import 'package:match_addict/core/widgets/mabar_ball.dart';
import 'package:match_addict/core/widgets/mabar_layers.dart';
import 'package:match_addict/features/live/commit_feedback.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/group_knockout/create_bracket_flow.dart';
import 'package:match_addict/features/schedule/schedule_widgets.dart';
import 'package:match_addict/features/schedule/mixed/manage_players_sheet.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/features/score_input/score_input_screen.dart';
import 'package:match_addict/features/score_input/widgets/score_board.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';

import '../../services/co_host_fixture.dart';
import '../hifi_golden.dart';
import 'schedule_fixture.dart';
import 'screen_harness.dart';

/// Input Skor + sheet yang mengubah turnamen di mode bersama (CH-10, logic.md 22.4/22.5.2): golden 24s/24y/24ab/24aj
/// (layar sungguhan, hasil commit disiapkan) + toast 24x/24aa (frame-nya Jadwal, CH-9), lalu AC-CH5/6/8/14a/17 dari
/// layar di atas relay tiruan ([CoHostWorld]). Frame memakai nama lengkap, fixture relay nama depan, jadi golden dan
/// AC dipisah.
const _s129 = [SetScore(side1: 12, side2: 9)];

/// Mutator skor yang jawabannya disiapkan test; sisanya turnamen tetap.
class _Scripted extends LoadedTournament {
  final Future<CommitResult> Function() script;
  _Scripted(super.active, this.script);

  @override
  Future<CommitResult> submitScore(String matchId, List<SetScore> sets, {MatchGame? openedAs}) => script();
}

const _names16 = [
  'Andi P', 'Budi S', 'Citra L', 'Dewi A', 'Eko M', 'Fajar K', 'Gita N', 'Hadi R', //
  'Indra W', 'Joko S', 'Kiki A', 'Lina M', 'Maya T', 'Nanda P', 'Oki S', 'Sari D',
];

/// Satu match di round [round] pada Court [court] (frame 24s/24y/24ab/24aj: 4 court, booking 3 jam, Americano 21).
ActiveTournament _frameTournament(int round, int court, MatchSpec spec) => mixedTournament(
  [
    for (var r = 1; r < round; r++) const <MatchSpec>[],
    [spec],
  ],
  roster: _names16,
  courtCount: 4,
  bookingHours: 3,
  courtOf: (r, i) => 'c$court',
);

Widget _screen(ActiveTournament a, String matchId, int elapsedMinutes, Future<CommitResult> Function() script) =>
    hifiScreen(
      // Animasi mati supaya bola "Menyimpan…" diam dan `pumpAndSettle` selesai.
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: ScoreInputScreen(matchId: matchId),
        ),
      ),
      overrides: [
        tournamentProvider.overrideWith(() => _Scripted(a, script)),
        clockProvider.overrideWithValue(() => fixtureStart.add(Duration(minutes: elapsedMinutes))),
      ],
    );

Future<void> _type(WidgetTester tester, List<int> digits) async {
  for (final d in digits) {
    await tester.tap(find.descendant(of: find.byType(ScoreKeypad), matching: find.text('$d')));
    await tester.pump();
  }
}

void main() {
  group('hasil commit → akibat layar (pure)', () {
    test('tabel outcome + toast', () {
      CommitOutcome o(CommitResult r) => commitOutcomeOf(r);
      String? t(CommitResult r) => commitNoticeOf(r)?.text;
      expect(o(CommitResult.saved), CommitOutcome.saved);
      expect(t(CommitResult.saved), isNull);
      expect(
        (o(const CommitResult.stale(KeepOpen())), t(const CommitResult.stale(KeepOpen()))),
        (CommitOutcome.stay, 'Data diperbarui · simpan lagi'),
      );
      expect(
        (o(const CommitResult.stale(MatchChanged('Court 2'))), t(const CommitResult.stale(MatchChanged('Court 2')))),
        (CommitOutcome.close, 'Court 2 sudah diubah di HP lain'),
      );
      expect(t(const CommitResult.stale(MatchChanged('SF1'))), 'SF1 sudah diubah di HP lain');
      expect(
        (o(const CommitResult.stale(ConflictRetry())), t(const CommitResult.stale(ConflictRetry()))),
        (CommitOutcome.close, 'Data diperbarui · ulangi'),
      );
      expect(t(const CommitResult.stale(RoundExists(5))), 'R5 sudah dibuat di HP lain');
      expect(
        (o(CommitResult.offline), t(CommitResult.offline)),
        (CommitOutcome.stay, 'Tidak ada internet · belum tersimpan'),
      );
      expect(
        (o(CommitResult.tooLarge), t(CommitResult.tooLarge)),
        (CommitOutcome.stay, 'Data terlalu besar · belum tersimpan'),
      );
      // Dicabut / link mati / PIN / versi tak cocok (HP sudah penonton, AC-CH16): tertutup tanpa teks (halaman penonton / layar PIN yang bicara).
      for (final r in [CommitResult.revoked, CommitResult.dead, CommitResult.needPin, CommitResult.versionMismatch]) {
        expect((o(r), t(r)), (CommitOutcome.close, null));
      }
      // Host `gone` (live berhenti) + sibuk + ditolak: isian tetap, tanpa teks baru.
      for (final r in [CommitResult.gone, CommitResult.busy, CommitResult.invalid]) {
        expect((o(r), t(r)), (CommitOutcome.stay, null));
      }
    });

    test('awaitCommit: jawaban sinkron (mode sendiri) tidak pernah menampilkan menunggu', () async {
      final waits = <bool>[];
      expect(await awaitCommit(SynchronousFuture(CommitResult.saved), waits.add), CommitResult.saved);
      expect(waits, isEmpty);
    });
  });

  group('golden', () {
    testWidgets('24s menyimpan: keypad/WO/kembali terkunci, kembali tidak menutup', (tester) async {
      final a = _frameTournament(3, 2, ('Citra L', 'Joko S', 'Dewi A', 'Kiki A', null, null));
      await expectMatchesHifi(
        tester,
        _screen(a, 'r3c1', 48, () => Completer<CommitResult>().future /* tidak pernah selesai */),
        '24s',
        act: (tester) async {
          await _type(tester, [1, 2]);
          await tester.tap(find.text('Simpan skor'));
          await tester.pump();
        },
      );
      // Terkunci: ketukan keypad dan kembali tidak berpengaruh.
      await _type(tester, [3]);
      expect(find.text('Citra L & Joko S menang 12–9'), findsOneWidget);
      expect(await tester.state<NavigatorState>(find.byType(Navigator)).maybePop(), isTrue);
      await tester.pump();
      expect(find.byType(ScoreInputScreen), findsOneWidget);
      expect(find.text('Menyimpan…'), findsOneWidget);
    });

    for (final (frame, round, court, spec, minutes, digits, result, toast) in [
      (
        '24y',
        4,
        3,
        ('Budi S', 'Sari D', 'Eko M', 'Lina M', null, null),
        64,
        [1, 3],
        const CommitResult.stale(KeepOpen()),
        'Data diperbarui · simpan lagi',
      ),
      (
        '24ab',
        5,
        1,
        ('Andi P', 'Hadi R', 'Citra L', 'Nanda P', null, null),
        70,
        [1, 2],
        CommitResult.offline,
        'Tidak ada internet · belum tersimpan',
      ),
      (
        '24aj',
        3,
        3,
        ('Gita N', 'Lina M', 'Hadi R', 'Maya T', null, null),
        50,
        [1, 1],
        CommitResult.tooLarge,
        'Data terlalu besar · belum tersimpan',
      ),
    ]) {
      testWidgets('$frame${frame == '24aj' ? ' AC-CH17' : ''} layar tetap terbuka dengan isian + toast', (
        tester,
      ) async {
        final a = _frameTournament(round, court, spec);
        await expectMatchesHifi(
          tester,
          _screen(a, 'r${round}c1', minutes, () async => result),
          frame,
          act: (tester) async {
            await _type(tester, digits);
            await tester.tap(find.text('Simpan skor'));
            await tester.pump();
            await tester.pump();
          },
        );
        expect(find.text(toast), findsOneWidget);
        expect(find.byType(ScoreInputScreen), findsOneWidget, reason: 'isian tetap');
        await tester.pump(const Duration(seconds: 3));
      });
    }

    for (final (frame, message) in [('24x', 'Court 2 sudah diubah di HP lain'), ('24aa', 'Data diperbarui · ulangi')]) {
      testWidgets('$frame toast', (tester) async {
        final at = hifiRect(frame, 'toast');
        await expectRegionMatchesHifi(
          tester,
          hifiStage(
            theme: MabarTheme.light(),
            at: at,
            child: MabarToast(message: message, icon: MabarIcons.arrowClockwise),
          ),
          frame,
          at,
          label: 'toast',
        );
      });
    }
  });

  group('AC dari layar (relay tiruan)', () {
    late CoHostWorld w;
    setUp(() => w = CoHostWorld());

    Widget app(ProviderContainer c, GoRouter router) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(
        theme: MabarTheme.light(),
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: true, padding: hifiSafeArea, viewPadding: hifiSafeArea),
          child: child!,
        ),
      ),
    );

    /// Input Skor di atas "Jadwal" palsu untuk HP [phone] dan match [matchId].
    Future<void> open(WidgetTester tester, Phone phone, String matchId) async {
      tester.view.physicalSize = const Size(390, 844) * hifiPixelRatio;
      tester.view.devicePixelRatio = hifiPixelRatio;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/schedule',
        routes: [
          GoRoute(path: '/schedule', builder: (_, _) => const Text('Jadwal')),
          GoRoute(
            path: '/score-input',
            builder: (_, state) => ScoreInputScreen(matchId: state.extra! as String),
          ),
        ],
      );
      await tester.pumpWidget(app(phone.c, router));
      router.push('/score-input', extra: matchId);
      await w.settle(tester);
      await tester.pump(const Duration(milliseconds: 400)); // transisi rute
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 3)); // toast
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      w.dispose();
    }

    testWidgets('AC-CH5 19B: dasar lama → toast "Court 2 sudah diubah di HP lain", layar tertutup, 12–9 bertahan', (
      tester,
    ) async {
      await w.startShared(tester);
      final c2 = w.host.match('Court 2');
      await open(tester, w.host, c2.id);
      await _type(tester, [1, 1]);
      expect(await w.rina!.ctl.submitScore(c2.id, _s129), CommitResult.saved);
      await w.cycle(tester); // HP host mengadopsi 12–9 selagi Input Skor terbuka
      final rev = w.rev;
      // Match sudah terisi di data yang diadopsi: tombolnya "Perbarui skor", isian 11–10 tetap.
      await tester.tap(find.text('Perbarui skor'));
      await w.settle(tester);
      expect(find.text('Court 2 sudah diubah di HP lain'), findsOneWidget);
      expect(find.text('Jadwal'), findsOneWidget);
      expect(w.rev, rev, reason: 'tanpa PUT');
      expect(w.host.match('Court 2').sets.single.side1, 12);
      await finish(tester);
    });

    testWidgets('AC-CH6 19C: match lain berubah → "Data diperbarui · simpan lagi", isian tetap, ketuk lagi tersimpan', (
      tester,
    ) async {
      await w.startShared(tester);
      final c3 = w.host.match('Court 3');
      await open(tester, w.host, c3.id);
      await _type(tester, [1, 3]);
      expect(
        await w.budi!.ctl.submitScore(w.host.match('Court 4').id, const [SetScore(side1: 10, side2: 11)]),
        CommitResult.saved,
      );
      await tester.tap(find.text('Simpan skor'));
      await w.settle(tester);
      expect(find.text('Data diperbarui · simpan lagi'), findsOneWidget);
      expect(find.byType(ScoreInputScreen), findsOneWidget);
      expect(find.textContaining('menang 13–8'), findsOneWidget, reason: 'isian tetap');
      expect(w.host.match('Court 3').sets, isEmpty);
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.text('Simpan skor'));
      await w.settle(tester);
      expect(find.text('Jadwal'), findsOneWidget);
      expect(w.host.match('Court 3').sets.single.side1, 13);
      await finish(tester);
    });

    testWidgets('AC-CH8 + AC-CH14a: tanpa sinyal → "Menyimpan…" 10 dtk terkunci, lalu toast offline, isian tetap', (
      tester,
    ) async {
      await w.startShared(tester);
      final rina = w.rina!;
      final c1 = rina.match('Court 1');
      rina.net.mode = NetMode.stall;
      await open(tester, rina, c1.id);
      await _type(tester, [1, 2]);
      await tester.tap(find.text('Simpan skor'));
      await w.settle(tester);
      expect(find.text('Menyimpan…'), findsOneWidget);
      await _type(tester, [3]);
      expect(find.textContaining('menang 12–9'), findsOneWidget, reason: 'keypad terkunci');
      await w.settle(tester, SharedSyncController.timeout);
      expect(find.text('Tidak ada internet · belum tersimpan'), findsOneWidget);
      expect(find.text('Menyimpan…'), findsNothing);
      expect(find.byType(ScoreInputScreen), findsOneWidget);
      expect(rina.match('Court 1').sets, isEmpty, reason: 'tidak ada perubahan yang tampil lalu hilang');
      // Ambil berkala yang macet ikut habis sebelum test selesai.
      rina.net.mode = NetMode.online;
      await w.settle(tester, SharedSyncController.timeout);
      await finish(tester);
    });

    testWidgets(
      'AC-CH14a Kelola pemain: Keluarkan di data basi → "Data diperbarui · ulangi" dan sheet menutup (24aa)',
      (tester) async {
        await w.startShared(tester);
        expect(await w.rina!.ctl.withdrawPlayer('p15'), CommitResult.saved);
        tester.view.physicalSize = const Size(390, 844) * hifiPixelRatio;
        tester.view.devicePixelRatio = hifiPixelRatio;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: w.host.c,
            child: MaterialApp(
              theme: MabarTheme.light(),
              home: Builder(
                builder: (context) =>
                    TextButton(onPressed: () => showManagePlayersSheet(context), child: const Text('Buka')),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Buka'));
        await w.settle(tester);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('Keluarkan').first);
        await w.settle(tester);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Data diperbarui · ulangi'), findsOneWidget);
        expect(find.text('Kelola pemain'), findsNothing, reason: 'sheet tertutup');
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        w.dispose();
      },
    );
    testWidgets(
      'AC-CH14a Kelola pemain: Tambah menunggu "Menyimpan…", baris terkunci; usap ke bawah tetap memberi toast',
      (tester) async {
        await w.startShared(tester);
        final rina = w.rina!;
        tester.view.physicalSize = const Size(390, 844) * hifiPixelRatio;
        tester.view.devicePixelRatio = hifiPixelRatio;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: rina.c,
            child: MaterialApp(
              theme: MabarTheme.light(),
              home: Builder(
                builder: (context) =>
                    TextButton(onPressed: () => showManagePlayersSheet(context), child: const Text('Buka')),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Buka'));
        await w.settle(tester);
        await tester.pump(const Duration(milliseconds: 400));
        rina.net.mode = NetMode.stall;
        await tester.enterText(find.byType(TextField), 'Zaki');
        await tester.pump();
        await tester.tap(find.text('Tambah'));
        await w.settle(tester);
        expect(find.text('Menyimpan…'), findsOneWidget);
        expect(find.byType(MabarSpinningBall), findsOneWidget);
        // Keluarkan mati selama menyimpan: ketukan tidak memulai commit kedua.
        await tester.tap(find.text('Keluarkan').first, warnIfMissed: false);
        await w.settle(tester);
        // Usap ke bawah menutup sheet tanpa lewat PopScope; hasilnya tetap harus tampil (AC-CH8).
        await tester.fling(find.text('Kelola pemain'), const Offset(0, 600), 2000);
        await tester.pump(const Duration(milliseconds: 600));
        await w.settle(tester, SharedSyncController.timeout);
        expect(find.text('Kelola pemain'), findsNothing, reason: 'sheet tertutup');
        expect(find.text('Tidak ada internet · belum tersimpan'), findsOneWidget);
        rina.net.mode = NetMode.online;
        await w.settle(tester, SharedSyncController.timeout);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        w.dispose();
      },
    );
  });

  group('AC-CH14a dialog tetap terbuka "Menyimpan…" (Akhiri, Batalkan Rn, Buat bagan)', () {
    Future<Completer<CommitResult>> open(
      WidgetTester tester,
      Future<CommitResult?> Function(BuildContext, Future<CommitResult> Function()) show,
      void Function(CommitResult? r) onResult,
    ) async {
      final done = Completer<CommitResult>();
      await tester.pumpWidget(
        MaterialApp(
          theme: MabarTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => onResult(await show(context, () => done.future)),
              child: const Text('Buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      return done;
    }

    Future<void> checkBusy(
      WidgetTester tester,
      String confirm,
      Completer<CommitResult> done,
      List<CommitResult?> got,
    ) async {
      await tester.tap(find.text(confirm));
      await tester.pump();
      expect(find.text('Menyimpan…'), findsOneWidget);
      expect(find.text(confirm), findsNothing);
      await tester.tap(find.text('Batal'), warnIfMissed: false);
      await tester.pump();
      expect(find.text('Menyimpan…'), findsOneWidget, reason: 'Batal mati selama menunggu');
      await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
      await tester.pump();
      expect(find.text('Menyimpan…'), findsOneWidget, reason: 'back tidak menutup');
      expect(got, isEmpty);
      done.complete(CommitResult.offline);
      await tester.pumpAndSettle();
      expect(find.text('Menyimpan…'), findsNothing);
      expect(got, [CommitResult.offline]);
    }

    testWidgets('Akhiri turnamen', (tester) async {
      final got = <CommitResult?>[];
      final a = _frameTournament(1, 1, ('Andi P', 'Budi S', 'Citra L', 'Dewi A', null, null));
      final done = await open(tester, (c, f) => confirmFinishTournament(c, a, f), got.add);
      await checkBusy(tester, 'Akhiri', done, got);
    });

    testWidgets('Batalkan Rn', (tester) async {
      final got = <CommitResult?>[];
      final done = await open(
        tester,
        (c, f) => showCommitConfirm(
          c,
          title: 'Batalkan R3?',
          message: 'Jadwal R3 dihapus.',
          confirmLabel: 'Batalkan R3',
          destructive: true,
          commit: f,
        ),
        got.add,
      );
      await checkBusy(tester, 'Batalkan R3', done, got);
    });

    testWidgets('Buat bagan', (tester) async {
      final got = <CommitResult?>[];
      final done = Completer<CommitResult>();
      await tester.pumpWidget(
        MaterialApp(
          theme: MabarTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => got.add(
                await showBusyDialog<CommitResult>(
                  context,
                  barrierDismissible: true,
                  run: () => done.future,
                  builder: (busy, cancel, confirm) =>
                      BuildBracketDialog(rows: const [], busy: busy, onCancel: cancel, onConfirm: confirm),
                ),
              ),
              child: const Text('Buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      await checkBusy(tester, 'Buat bagan', done, got);
    });
  });
}
