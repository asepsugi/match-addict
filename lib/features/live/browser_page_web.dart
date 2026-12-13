import 'dart:js_interop';

@JS('window.location.reload')
external void _reload();

@JS('window.addEventListener')
external void _addEventListener(JSString type, JSFunction listener);

@JS('window.removeEventListener')
external void _removeEventListener(JSString type, JSFunction listener);

/// `location.reload()`: boot ulang penuh. `location.replace(href)` tidak cukup karena URL Flutter web selalu ber-`#/`
/// (navigasi fragmen saja, app tidak boot ulang); reload menjaga hash dan tidak menambah riwayat.
void reloadPage() => _reload();

/// Mendengar event `online`; hasilnya membatalkan.
void Function() listenOnline(void Function() onOnline) {
  final listener = ((JSAny? _) => onOnline()).toJS;
  _addEventListener('online'.toJS, listener);
  return () => _removeEventListener('online'.toJS, listener);
}
