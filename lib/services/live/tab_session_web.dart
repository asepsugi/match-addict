import 'dart:js_interop';

import 'tab_session.dart';

extension type _Storage._(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
  external void removeItem(JSString key);
  external int get length;
  external JSString? key(int index);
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
  List<({String code, String t, String s})> entries() {
    try {
      final storage = _sessionStorage;
      return [
        for (var i = 0; i < storage.length; i++)
          if (TabSession.codeOf(storage.key(i)?.toDart ?? '') case final code?)
            if (read(code) case final e?) (code: code, t: e.t, s: e.s),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  void clear(String code) {
    try {
      _sessionStorage.removeItem(TabSession.key(code).toJS);
    } catch (_) {}
  }
}
