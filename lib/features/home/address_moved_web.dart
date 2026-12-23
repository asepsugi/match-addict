import 'dart:js_interop';

@JS('window.open')
external void _open(JSString url, JSString target, JSString features);

/// Tab baru: turnamen yang sedang berjalan di alamat lama tetap terbuka.
void openNewAddress(String url) => _open(url.toJS, '_blank'.toJS, 'noopener'.toJS);
