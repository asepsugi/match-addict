import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/core/theme/mabar_theme.dart';
import 'package:match_addict/core/widgets/mabar_layers.dart';

/// Durasi toast: tanpa tombol 2,4 detik, bertombol 8 detik (24be), hilang lebih cepat saat tombol diketuk / ditutup.
void main() {
  late VoidCallback Function(String, {({String label, VoidCallback onTap})? action}) show;
  late List<String> taps;

  Future<void> pumpHost(WidgetTester tester) async {
    taps = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: MabarTheme.light(),
        home: Builder(
          builder: (context) {
            show = (message, {action}) => showMabarToast(context, message, action: action);
            return const Scaffold();
          },
        ),
      ),
    );
  }

  testWidgets('tanpa tombol hilang setelah 2,4 detik', (tester) async {
    await pumpHost(tester);
    show('Halo');
    await tester.pump();
    expect(find.text('Halo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2300));
    expect(find.text('Halo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Halo'), findsNothing);
  });

  testWidgets('bertombol: masih ada di 2,4 detik, hilang di 8 detik', (tester) async {
    await pumpHost(tester);
    show('Halo', action: (label: 'Buka', onTap: () => taps.add('buka')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.text('Buka'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 5400));
    expect(find.text('Buka'), findsOneWidget, reason: '7,9 detik');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Buka'), findsNothing);
    expect(taps, isEmpty);
  });

  testWidgets('bertombol: ketuk tombol → aksi jalan dan toast hilang, timer tidak menutup dua kali', (tester) async {
    await pumpHost(tester);
    show('Halo', action: (label: 'Buka', onTap: () => taps.add('buka')));
    await tester.pump();
    await tester.tap(find.text('Buka'));
    await tester.pump();
    expect(taps, ['buka']);
    expect(find.text('Halo'), findsNothing);
    await tester.pump(const Duration(seconds: 9));
  });

  testWidgets('penutup yang dikembalikan menutup toast lebih awal dan boleh dipanggil berulang', (tester) async {
    await pumpHost(tester);
    final dismiss = show('Halo', action: (label: 'Buka', onTap: () {}));
    await tester.pump();
    dismiss();
    await tester.pump();
    expect(find.text('Halo'), findsNothing);
    dismiss();
    await tester.pump(const Duration(seconds: 9));
  });
}
