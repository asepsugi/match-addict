// `navigator.storage.persist()` sekali setelah klaim serah berhasil (logic.md 22.6, 22.8a langkah 5): minta browser
// tidak menghapus IndexedDB host baru. Hasilnya diabaikan; native tidak perlu apa-apa.
export 'persist_storage_stub.dart' if (dart.library.js_interop) 'persist_storage_web.dart';
