import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/features/live/co_host_mode.dart';
import 'package:match_addict/features/live/co_host_pin_screen.dart';
import 'package:match_addict/features/live/co_host_screen.dart';
import 'package:match_addict/features/live/co_host_session.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/features/score_input/score_input_screen.dart';
import 'package:match_addict/features/score_input/widgets/score_board.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/tab_session.dart' hide CoHostCredential;
import 'package:match_addict/services/storage/co_host_store.dart';

import '../../services/co_host_fixture.dart';
import '../hifi_golden.dart';
import 'screen_harness.dart';

/// Golden layar PIN co-host, frame 24ak–24an (24ao = halaman penonton + toast, CH-9). Data 19K: Rina membuka link
/// undangan Co-host 1 (PIN 4831) ke "Mabar Jumat PB Garuda · Americano 21". Relay = [FakeRelay] sungguhan lewat
/// [CoHostSession] asli, jadi "sisa n kali" datang dari relay.
void main() {
  late CoHostWorld w;
  late Net net;
  late MemoryTabSession tab;
  late List<String> requests;

  setUp(() => w = CoHostWorld());

  // Timer ambil HP host (relay bersama) harus batal sebelum pemeriksaan timer `testWidgets`.
  void tw(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        try {
          await body(tester);
        } finally {
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
          w.dispose();
        }
      });

  /// Layar PIN di atas sesi co-host asli HP Rina; animasi dimatikan supaya bola "Memeriksa…" diam (pumpAndSettle).
  Future<Widget> pinScreen(WidgetTester tester, {NetMode mode = NetMode.online, GoRouter? router}) async {
    await w.startGaruda();
    await w.invite(rinaToken, rinaPin);
    await w.settle(tester);
    net = Net(w.fake)..mode = mode;
    tab = MemoryTabSession();
    requests = [];
    final client = MockClient((req) {
      requests.add('${req.method} ${req.url.path}');
      return net.client
          .send(
            http.Request(req.method, req.url)
              ..headers.addAll(req.headers)
              ..bodyBytes = req.bodyBytes,
          )
          .then(http.Response.fromStream);
    });
    final overrides = [
      ...coHostModeOverrides((code: garudaCode, token: rinaToken), CoHostStore(null)),
      tabSessionProvider.overrideWithValue(tab),
      clockProvider.overrideWithValue(() => w.now),
      liveRelayProvider.overrideWithValue(LiveRelay(base: Uri.parse('https://relay.test'), client: client)),
    ];
    if (router != null) return hifiRouterScreen(router, overrides: overrides);
    return hifiScreen(
      Builder(
        builder: (context) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: const CoHostPinScreen()),
      ),
      overrides: overrides,
    );
  }

  Future<void> typePin(WidgetTester tester, String pin) async {
    for (final d in pin.split('')) {
      await tester.tap(find.bySemanticsLabel(d));
      await tester.pump();
    }
  }

  /// Layar PIN siap: cek pertama (GET tanpa sesi) sudah kembali.
  Future<void> ready(WidgetTester tester) async {
    await w.settle(tester);
    await tester.pumpAndSettle();
  }

  tw('24ak kosong: kotak pertama aktif, tanpa tombol kembali', (tester) async {
    final screen = await pinScreen(tester);
    await expectMatchesHifi(tester, screen, '24ak', act: ready);
    expect(find.text('Mabar Jumat PB Garuda · Americano 21'), findsOneWidget);
    expect(find.bySemanticsLabel('Kembali'), findsNothing);
    expect(find.bySemanticsLabel('PIN, 0 dari 4 angka'), findsOneWidget);
  });

  tw('24al memeriksa: keypad mati, "Memeriksa…", angka tetap tampil', (tester) async {
    final screen = await pinScreen(tester);
    await expectMatchesHifi(
      tester,
      screen,
      '24al',
      act: (tester) async {
        await ready(tester);
        net.mode = NetMode.stall; // relay belum menjawab
        await typePin(tester, '4381');
      },
    );
    expect(find.text('Memeriksa…'), findsOneWidget);
    // Keypad terkunci: ketukan tidak menambah apa pun (kotak penuh pun tidak ada permintaan baru).
    final before = requests.length;
    await tester.tap(find.bySemanticsLabel('Hapus'));
    await tester.pump();
    expect(find.bySemanticsLabel('PIN, 4 dari 4 angka'), findsOneWidget);
    expect(requests.length, before);
    expect(tester.getSemantics(find.bySemanticsLabel('5')), isSemantics(isEnabled: false));
    // Batas tunggu 10 dtk habis → "Tidak ada internet" (toast), timer relay 15 dtk selesai, toast hilang.
    await tester.pump(const Duration(seconds: 11));
    expect(find.text('Tidak ada internet'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 3));
  });

  tw('24am salah: sisa 4 kali dari relay; hilang saat angka berikutnya diketik (AC-CH20)', (tester) async {
    final screen = await pinScreen(tester);
    await expectMatchesHifi(
      tester,
      screen,
      '24am',
      act: (tester) async {
        await ready(tester);
        await typePin(tester, '4381');
        await w.settle(tester);
      },
    );
    expect(find.text('PIN salah · sisa 4 kali'), findsOneWidget);
    expect(find.bySemanticsLabel('PIN, 0 dari 4 angka'), findsOneWidget);
    // Salah lagi: sisa 3 (dihitung relay).
    await typePin(tester, '1111');
    await w.settle(tester);
    expect(find.text('PIN salah · sisa 3 kali'), findsOneWidget);
    // Teks tetap sampai angka berikutnya diketik.
    await tester.tap(find.bySemanticsLabel('4'));
    await tester.pump();
    expect(find.textContaining('PIN salah'), findsNothing);
    // PIN benar sesudah salah → masuk (sesi tab tersimpan), hitungan salah tetap 2.
    await tester.tap(find.bySemanticsLabel('Hapus'));
    await tester.pump();
    await typePin(tester, rinaPin);
    await w.settle(tester);
    expect(tab.read(garudaCode), isNotNull);
    expect(w.fake.state(garudaCode)!.cohosts.first.fails, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  tw('24an tanpa internet: isian tetap, keypad aktif, toast; ⌫ lalu angka ke-4 memeriksa lagi', (tester) async {
    final screen = await pinScreen(tester);
    await expectMatchesHifi(
      tester,
      screen,
      '24an',
      act: (tester) async {
        await ready(tester);
        net.mode = NetMode.offline;
        await typePin(tester, '4831');
        await w.settle(tester);
      },
    );
    expect(find.text('Tidak ada internet'), findsOneWidget);
    expect(find.bySemanticsLabel('PIN, 4 dari 4 angka'), findsOneWidget);
    expect(find.textContaining('PIN salah'), findsNothing);
    expect(w.fake.state(garudaCode)!.cohosts.first.fails, 0); // tidak dihitung salah
    expect(tester.getSemantics(find.bySemanticsLabel('5')), isSemantics(isEnabled: true));
    // Tidak ada pemeriksaan otomatis saat online lagi; ⌫ + angka ke-4 memeriksa.
    net.mode = NetMode.online;
    final posts = requests.where((r) => r.startsWith('POST')).length;
    await w.settle(tester, const Duration(seconds: 3));
    expect(requests.where((r) => r.startsWith('POST')).length, posts);
    await tester.tap(find.bySemanticsLabel('Hapus'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('1'));
    await w.settle(tester);
    expect(tab.read(garudaCode), isNotNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  tw('area ketuk keypad ≥ 48; PIN benar menyimpan sesi tab (AC-CH21)', (tester) async {
    final screen = await pinScreen(tester);
    await tester.pumpWidget(screen);
    await ready(tester);
    for (final label in ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'Hapus']) {
      final size = tester.getSize(find.bySemanticsLabel(label));
      expect(size.height, greaterThanOrEqualTo(48), reason: label);
      expect(size.width, greaterThanOrEqualTo(48), reason: label);
    }
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Hapus'), findsOneWidget);
    handle.dispose();
    // 4831 → sesi tab (HP dikunci / muat ulang = R14 tanpa layar PIN, diuji di co_host_entry_test).
    await typePin(tester, rinaPin);
    await w.settle(tester);
    expect(tab.read(garudaCode), isNotNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  tw(
    'AC-CH20 sesi 24 jam habis: commit dari Input Skor dijawab needPin → Input Skor tertutup, entri tab terhapus, layar PIN',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844) * hifiPixelRatio;
      tester.view.devicePixelRatio = hifiPixelRatio;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const CoHostScreen()),
          GoRoute(
            path: '/score-input',
            builder: (_, state) => ScoreInputScreen(matchId: state.extra! as String),
          ),
        ],
      );
      final screen = await pinScreen(tester, router: router);
      await tester.pumpWidget(screen);
      await ready(tester);
      await typePin(tester, rinaPin);
      await w.settle(tester);
      await tester.pumpAndSettle();
      expect(tab.read(garudaCode), isNotNull);
      expect(find.byType(CoHostPinScreen), findsNothing, reason: 'sudah masuk, Jadwal tampil');

      final active = ProviderScope.containerOf(tester.element(find.byType(CoHostScreen))).read(tournamentProvider)!;
      unawaited(router.push('/score-input', extra: active.matchesOfRound(active.roundCount).first.id));
      await tester.pumpAndSettle();
      expect(find.byType(ScoreInputScreen), findsOneWidget);

      // Sesi tab lewat 24 jam: tulisan berikutnya ditolak relay dengan 401 `pin`.
      w.now = w.now.add(const Duration(hours: 24, minutes: 2));
      for (final d in [1, 2]) {
        await tester.tap(find.descendant(of: find.byType(ScoreKeypad), matching: find.text('$d')));
        await tester.pump();
      }
      await tester.tap(find.text('Simpan skor'));
      await w.settle(tester);
      await tester.pumpAndSettle();

      expect(find.byType(ScoreInputScreen), findsNothing, reason: 'Input Skor tertutup');
      expect(tab.read(garudaCode), isNull, reason: 'entri sessionStorage terhapus');
      expect(find.byType(CoHostPinScreen), findsOneWidget);
      expect(find.text('Mabar Jumat PB Garuda · Americano 21'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 11));
    },
  );
}
