import 'dart:js_interop';

@JS('navigator.storage')
external _StorageManager? get _storage;

extension type _StorageManager(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> persist();
}

/// Browser tanpa `navigator.storage` (konteks tidak aman, WebView lama) atau yang menolak: diam, hasil diabaikan.
void persistStorage() {
  try {
    _storage?.persist().toDart.then((_) {}, onError: (Object _) {});
  } catch (_) {}
}
