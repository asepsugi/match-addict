// Boot ulang halaman dan event `online` browser untuk klaim serah tertunda (docs/data.md → Klaim tertunda). Native tidak
// pernah tertunda (`claimUndo` hanya ada di web), jadi stub tidak melakukan apa-apa.
export 'browser_page_stub.dart' if (dart.library.js_interop) 'browser_page_web.dart';
