import 'dart:js_interop';

@JS('navigator.userAgent')
external JSString get _userAgent;

@JS('window.location.assign')
external void _assign(JSString url);

String userAgent() => _userAgent.toDart;

/// Navigasi ke `intent://…`: WebView menyerahkannya ke Android, halaman ini tetap (tidak ada yang dilepas, 22.8b).
void openExternal(String url) => _assign(url.toJS);
