import 'dart:js_interop';

@JS('navigator.storage')
external _StorageManager? get _storage;

extension type _StorageManager(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> persist();
}

/// Browser tanpa `navigator.storage` (konteks tidak aman, WebView lama) atau yang menolak: diam, hasil diabaikan.
/// Future selesai saat jawaban browser sampai (pemanggil boleh `await` sebelum pindah alamat, review L-2).
Future<void> persistStorage() async {
  try {
    final storage = _storage;
    if (storage != null) await storage.persist().toDart.timeout(const Duration(seconds: 3));
  } catch (_) {}
}
