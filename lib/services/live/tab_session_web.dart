import 'dart:js_interop';

import 'tab_session.dart';

extension type _Storage._(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
  external void removeItem(JSString key);
}

@JS('sessionStorage')
external _Storage get _sessionStorage;

TabSession browserTabSession() => _WebTabSession();

/// `window.sessionStorage`. Akses bisa melempar (mode privat tertentu, cookie diblokir): dianggap tidak ada entri,
/// jadi co-host tinggal ditanya PIN lagi.
class _WebTabSession implements TabSession {
  @override
  ({String t, String s})? read(String code) {
    try {
      return TabSession.decode(_sessionStorage.getItem(TabSession.key(code).toJS)?.toDart);
    } catch (_) {
      return null;
    }
  }

  @override
  void write(String code, {required String t, required String s}) {
    try {
      _sessionStorage.setItem(TabSession.key(code).toJS, TabSession.encode(t, s).toJS);
    } catch (_) {}
  }

  @override
  void clear(String code) {
    try {
      _sessionStorage.removeItem(TabSession.key(code).toJS);
    } catch (_) {}
  }
}
