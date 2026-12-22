import 'package:flutter_test/flutter_test.dart';
import 'package:match_addict/services/live/in_app_browser.dart';
import 'package:match_addict/services/live/live_relay.dart';

/// "Buka di browser" (logic.md 22.8b): deteksi browser dalam-app dari user agent (tabel UA nyata CH-17,
/// `docs/infra.md` → Uji perangkat simpanan web) dan link `#/host/KODE-H`. Nama test = ID 22.12.

const _h = '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';

void main() {
  group('InAppBrowser', () {
    // (wadah, user agent, hasil). Baris CH-17 memakai inti UA dari HP host; sisanya bentuk UA publik.
    const table = [
      (
        'Chrome Android tab (CH-17)',
        'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Mobile '
            'Safari/537.36',
        InAppBrowser.none,
      ),
      (
        'Layar Utama Android = Chrome (CH-17)',
        'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Mobile '
            'Safari/537.36',
        InAppBrowser.none,
      ),
      (
        'link dari WhatsApp Android: Chrome penuh, tanpa ; wv (CH-17)',
        'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Mobile '
            'Safari/537.36',
        InAppBrowser.none,
      ),
      (
        'Chrome Custom Tabs: UA sama dengan Chrome',
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile '
            'Safari/537.36',
        InAppBrowser.none,
      ),
      (
        'Instagram Android (CH-17)',
        'Mozilla/5.0 (Linux; Android 10; Redmi Note 8 Pro Build/QP1A.190711.020; wv) AppleWebKit/537.36 (KHTML, '
            'like Gecko) Version/4.0 Chrome/159.0.0.0 Mobile Safari/537.36 Instagram 458.0.0.0.0 Android (29/10; '
            '440dpi; 1080x2134; Xiaomi/Redmi; Redmi Note 8 Pro; begonia; mt6785; in_ID; 700000000) IABMV/1',
        InAppBrowser.androidInstagram,
      ),
      (
        'WebView Android lain (; wv) tanpa penanda app)',
        'Mozilla/5.0 (Linux; Android 13; SM-A536E Build/TP1A.220624.014; wv) AppleWebKit/537.36 (KHTML, like Gecko) '
            'Version/4.0 Chrome/131.0.0.0 Mobile Safari/537.36',
        InAppBrowser.android,
      ),
      (
        'Facebook Android',
        'Mozilla/5.0 (Linux; Android 13; SM-A536E Build/TP1A.220624.014; wv) AppleWebKit/537.36 (KHTML, like Gecko) '
            'Version/4.0 Chrome/131.0.0.0 Mobile Safari/537.36 [FB_IAB/FB4A;FBAV/490.0.0.0;]',
        InAppBrowser.android,
      ),
      (
        'WhatsApp Android dengan penanda app',
        'Mozilla/5.0 (Linux; Android 13; SM-A536E) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile '
            'Safari/537.36 WhatsApp/2.24.1',
        InAppBrowser.android,
      ),
      (
        'Safari tab iOS (CH-17)',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Version/27.2 Mobile/15E148 Safari/604.1',
        InAppBrowser.none,
      ),
      (
        'Layar Utama iOS / link dari WhatsApp iOS = Safari (CH-17)',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Version/27.2 Mobile/15E148 Safari/604.1',
        InAppBrowser.none,
      ),
      (
        'SFSafariViewController: UA sama dengan Safari (risiko diterima)',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Version/17.5 Mobile/15E148 Safari/604.1',
        InAppBrowser.none,
      ),
      (
        'Chrome iOS',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'CriOS/131.0.6778.73 Mobile/15E148 Safari/604.1',
        InAppBrowser.none,
      ),
      (
        'Instagram iOS: Safari/ ada, penanda app (CH-17)',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 27_2_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Mobile/24B156 Instagram 458.0.0.0.0 (iPhone17,3; iOS 27_2_1; in_ID; id; scale=3.00; 1206x2622; '
            'IABMV/1) Safari/604.1',
        InAppBrowser.ios,
      ),
      (
        'Facebook iOS',
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) '
            'Mobile/15E148 [FBAN/FBIOS;FBAV/490.0.0.0;FBBV/1;FBDV/iPhone15,2;FBMD/iPhone;FBSN/iOS;FBSV/17.5]',
        InAppBrowser.ios,
      ),
      (
        'WebView iOS tanpa penanda (tanpa Safari/)',
        'Mozilla/5.0 (iPad; CPU OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148',
        InAppBrowser.ios,
      ),
      (
        'Chrome desktop',
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 '
            'Safari/537.36',
        InAppBrowser.none,
      ),
      ('UA kosong (native)', '', InAppBrowser.none),
    ];
    for (final (name, ua, expected) in table) {
      test('22.8b deteksi $name → ${expected.name}', () => expect(InAppBrowser.of(ua), expected));
    }

    test('keputusan 180 tombol hanya Instagram Android; WebView lain dan iPhone tanpa tombol (179)', () {
      expect(InAppBrowser.androidInstagram.canOpenExternal, isTrue);
      expect(InAppBrowser.android.canOpenExternal, isFalse);
      expect(InAppBrowser.ios.canOpenExternal, isFalse);
      expect(InAppBrowser.none.canOpenExternal, isFalse);
    });

    test('22.8b deteksi alamat browser luar: intent:// membawa fragment #/host/, iOS dan biasa null', () {
      final link = LiveRelay.hostLink('K7M2QX', _h);
      expect(link, 'https://asepsugi.github.io/match-addict/#/host/K7M2QX-$_h');
      expect(
        InAppBrowser.androidInstagram.externalLink(link),
        'intent://asepsugi.github.io/match-addict/#/host/K7M2QX-$_h#Intent;scheme=https;end',
      );
      expect(InAppBrowser.android.externalLink(link), isNull, reason: 'keputusan 180');
      expect(InAppBrowser.ios.externalLink(link), isNull);
      expect(InAppBrowser.none.externalLink(link), isNull);
      expect(InAppBrowser.androidInstagram.externalLink('http://127.0.0.1:8899/#/host/K7M2QX-$_h'), isNull);
    });
  });

  group('LiveRelay.hostIn (22.8b)', () {
    Uri page(String fragment) => Uri.parse('https://asepsugi.github.io/match-addict/#$fragment');

    test('hostIn membaca kode + H; kode dinormalkan huruf besar, H huruf kecil', () {
      expect(LiveRelay.hostIn(page('/host/K7M2QX-$_h')), (code: 'K7M2QX', token: _h));
      expect(LiveRelay.hostIn(page('/host/k7m2qx-${_h.toUpperCase()}')), (code: 'K7M2QX', token: _h));
      expect(LiveRelay.hostIn(Uri.parse(LiveRelay.hostLink('K7M2QX', _h))), (code: 'K7M2QX', token: _h));
    });

    test('hostIn bentuk salah → null', () {
      expect(LiveRelay.hostIn(page('/host/K7M2QX-${_h.substring(1)}')), isNull, reason: 'H 63 hex');
      expect(LiveRelay.hostIn(page('/host/K7M2QX-${_h}0')), isNull, reason: 'H 65 hex');
      expect(LiveRelay.hostIn(page('/host/K7M2Q-$_h')), isNull, reason: 'kode 5 huruf');
      expect(LiveRelay.hostIn(page('/host/K7M2Q1-$_h')), isNull, reason: 'huruf di luar alfabet kode');
      expect(LiveRelay.hostIn(page('/host/K7M2QX-${'g' * 64}')), isNull, reason: 'bukan hex');
      expect(LiveRelay.hostIn(page('/co/K7M2QX-4HTW9R4HTW9R4HTW9R4H')), isNull, reason: 'link co-host');
      expect(LiveRelay.hostIn(page('/live/K7M2QX')), isNull);
      expect(LiveRelay.hostIn(Uri.parse('https://asepsugi.github.io/match-addict/')), isNull);
      expect(LiveRelay.coHostIn(page('/host/K7M2QX-$_h')), isNull, reason: 'link host bukan link co-host');
      expect(LiveRelay.codeIn(page('/host/K7M2QX-$_h')), isNull);
    });
  });
}
