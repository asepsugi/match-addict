import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mabar_icons.dart';
import '../../core/theme/mabar_theme.dart';
import '../../core/widgets/mabar_ball.dart';
import '../../core/widgets/mabar_controls.dart';
import '../../core/widgets/mabar_layers.dart';
import 'co_host_session.dart';

/// Layar PIN co-host (22.7a, frame 24ak–24an): 4 kotak + keypad sendiri. Angka ke-4 langsung diperiksa lewat
/// [CoHostSession.submitPin]; selama memeriksa keypad mati. Hasil `ok`/`dead`/`revoked`/`gone` mengganti fase sesi,
/// jadi layar ini tidak berbuat apa-apa untuknya (24ao = halaman penonton + toast milik CH-9).
class CoHostPinScreen extends ConsumerStatefulWidget {
  const CoHostPinScreen({super.key});

  @override
  ConsumerState<CoHostPinScreen> createState() => _CoHostPinScreenState();
}

class _CoHostPinScreenState extends ConsumerState<CoHostPinScreen> {
  String _pin = '';

  /// "PIN salah · sisa n kali" tampil sampai angka berikutnya diketik (24am).
  bool _wrong = false;

  void _type(int d) {
    if (_pin.length >= 4) return;
    setState(() {
      _pin += '$d';
      _wrong = false;
    });
    if (_pin.length == 4) unawaited(_submit());
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _wrong = false;
    });
  }

  Future<void> _submit() async {
    final result = await ref.read(coHostSessionProvider.notifier).submitPin(_pin);
    if (!mounted) return;
    switch (result) {
      case PinResult.wrong:
        setState(() {
          _pin = '';
          _wrong = true;
        });
      case PinResult.offline:
        // Isian tetap (tidak dihitung salah); periksa lagi = ⌫ lalu angka ke-4 (24an). Toast di atas keypad.
        final safeBottom = MediaQuery.paddingOf(context).bottom.clamp(12.0, double.infinity);
        showMabarToast(
          context,
          'Tidak ada internet',
          icon: MabarIcons.wifiSlash,
          bottom: _keypadHeight(safeBottom) + 12,
        );
      case _:
        break;
    }
  }

  static double _keypadHeight(double safeBottom) => 24 + 4 * MabarSize.keypadKey + 3 * 8 + safeBottom;

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(coHostSessionProvider);
    final name = session.tournamentName;
    final format = session.tournamentFormat;
    final subtitle = [if (name != null) name, if (format != null) format].join(' · ');
    final safeBottom = MediaQuery.paddingOf(context).bottom.clamp(12.0, double.infinity);
    final busy = session.busy;
    final left = session.pinLeft;
    final feedback = busy
        ? null
        : _wrong
        ? (left == null ? 'PIN salah' : 'PIN salah · sisa $left kali')
        : '';
    return Scaffold(
      backgroundColor: MabarColors.paper,
      body: Column(
        children: [
          MabarAppBar(title: 'Co-host', subtitle: subtitle.isEmpty ? null : subtitle),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'PIN',
                    style: MabarType.body.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: MabarColors.ink3),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    label: 'PIN, ${_pin.length} dari 4 angka',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 4; i++) ...[
                          if (i > 0) const SizedBox(width: 12),
                          _PinBox(digit: i < _pin.length ? _pin[i] : null, current: i == _pin.length && !busy),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: SizedBox(
                      height: 21,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (busy) ...[const MabarSpinningBall(size: 20), const SizedBox(width: 8)],
                          Text(
                            busy ? 'Memeriksa…' : feedback!,
                            style: MabarType.body.copyWith(
                              fontSize: 15,
                              height: 1.4,
                              color: _wrong && !busy ? MabarColors.clay : MabarColors.ink2,
                              fontWeight: _wrong && !busy ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 24, 16, safeBottom),
            child: _Keypad(enabled: !busy, onDigit: _type, onBackspace: _backspace),
          ),
        ],
      ),
    );
  }
}

/// `.pinbox` — angka tampil apa adanya (PIN disebut lisan); kotak aktif bergaris tebal.
class _PinBox extends StatelessWidget {
  final String? digit;
  final bool current;
  const _PinBox({required this.digit, required this.current});

  @override
  Widget build(BuildContext context) => Container(
    width: 60,
    height: 72,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: MabarColors.card,
      borderRadius: BorderRadius.circular(MabarRadius.button),
      border: Border.all(color: current ? MabarColors.ink : MabarColors.line, width: current ? 2 : 1.5),
    ),
    child: digit == null
        ? null
        : Text(digit!, style: MabarType.numM.copyWith(fontSize: 36, height: 1, color: MabarColors.ink)),
  );
}

/// `.keypad` — 1–9, kosong, 0, ⌫ (tombol ketiga baris terakhir). Mati seluruhnya saat memeriksa (24al).
class _Keypad extends StatelessWidget {
  final bool enabled;
  final ValueChanged<int> onDigit;
  final VoidCallback onBackspace;
  const _Keypad({required this.enabled, required this.onDigit, required this.onBackspace});

  @override
  Widget build(BuildContext context) {
    Widget digit(int d) => _Key(
      label: '$d',
      onTap: enabled ? () => onDigit(d) : null,
      child: Text(
        '$d',
        style: MabarType.body.copyWith(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          fontVariations: const [FontVariation('wdth', 85)],
          height: 1,
          color: enabled ? MabarColors.ink : MabarColors.off,
        ),
      ),
    );
    final keys = <Widget>[
      for (var d = 1; d <= 9; d++) digit(d),
      const SizedBox.shrink(),
      digit(0),
      _Key(
        label: 'Hapus',
        onTap: enabled ? onBackspace : null,
        child: Icon(MabarIcons.backspace, size: MabarSize.icon, color: enabled ? MabarColors.ink2 : MabarColors.off),
      ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < 4; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var c = 0; c < 3; c++) ...[if (c > 0) const SizedBox(width: 8), Expanded(child: keys[r * 3 + c])],
            ],
          ),
        ],
      ],
    );
  }
}

class _Key extends StatelessWidget {
  final Widget child;
  final String label;
  final VoidCallback? onTap;
  const _Key({required this.child, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return Semantics(
      button: true,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: off ? Colors.transparent : MabarColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MabarRadius.button),
          side: off ? const BorderSide(color: MabarColors.line) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: MabarSize.keypadKey,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
