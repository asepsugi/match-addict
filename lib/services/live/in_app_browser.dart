/// Browser dalam-app tempat halaman dibuka (logic.md 22.8b). WebView dalam-app punya wadah simpanan sendiri, jadi host
/// baru hasil serah di sana perlu "Buka di browser" supaya turnamennya tersimpan di browser HP.
enum InAppBrowser {
  /// WebView Android lain (UA `; wv)`, atau penanda app di Android): browser luar belum terbukti bisa dibuka.
  android,

  /// Instagram Android (`Instagram` + `; wv)`): `intent://` terbukti membuka Chrome (CH-17).
  androidInstagram,

  /// Browser dalam-app iPhone/iPad (tanpa `Safari/`, atau penanda app). Browser luar tidak bisa dibuka (CH-17:
  /// `x-safari-https://` mati), jadi tanpa tombol (keputusan 179).
  ios,

  /// Browser biasa, termasuk Chrome Custom Tabs dan `SFSafariViewController` (UA sama dengan browser biasa).
  none;

  static const _appMarkers = ['FBAN', 'FBAV', 'Instagram', 'Line/', 'WhatsApp'];
  static final _ios = RegExp('iPhone|iPad|iPod');

  static InAppBrowser of(String userAgent) {
    final marked = _appMarkers.any(userAgent.contains);
    if (_ios.hasMatch(userAgent)) return marked || !userAgent.contains('Safari/') ? ios : none;
    if (userAgent.contains('Android')) {
      if (userAgent.contains('Instagram') && userAgent.contains('; wv)')) return androidInstagram;
      return marked || userAgent.contains('; wv)') ? android : none;
    }
    return none;
  }

  /// Alamat yang membuka [link] (https) di browser luar; null = tidak bisa dibuka dari sini, tombol tidak tampil.
  /// Android: `intent://…#Intent;scheme=https;end` (terbukti membuka Chrome, CH-17). Fragment `#/host/…` di dalam
  /// [link] ikut: Android mengurai intent dari `#` terakhir.
  String? externalLink(String link) {
    const https = 'https://';
    if (this != androidInstagram || !link.startsWith(https)) return null;
    return 'intent://${link.substring(https.length)}#Intent;scheme=https;end';
  }

  /// Keputusan 180: hanya penanda app yang terbukti uji HP (CH-17) = [androidInstagram]. WebView Android lain (FB,
  /// Line, WhatsApp, `; wv)` polos) belum teruji, jadi tanpa tombol.
  bool get canOpenExternal => this == androidInstagram;
}
