// "Buka di browser" (logic.md 22.8b): user agent halaman dan membuka alamat `intent://…` di browser luar. Hanya web
// yang bisa berada di browser dalam-app; stub native tidak melakukan apa-apa.
export 'open_external_stub.dart' if (dart.library.js_interop) 'open_external_web.dart';
