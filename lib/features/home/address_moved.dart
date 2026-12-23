// Alamat web pindah ke app.matchset.id (keputusan 229). Baris di Beranda hanya muncul di alamat lama, jadi build yang
// sama di alamat baru (atau native) tidak pernah menampilkannya.
export 'address_moved_stub.dart' if (dart.library.js_interop) 'address_moved_web.dart';

const newAddress = 'https://app.matchset.id/';

bool isOldAddress(Uri page) => page.host == 'asepsugi.github.io';
