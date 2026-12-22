import 'dart:js_interop';

@JS('window.sessionStorage.setItem')
external void _set(JSString key, JSString value);

@JS('window.sessionStorage.getItem')
external JSString? _get(JSString key);

@JS('window.sessionStorage.removeItem')
external void _remove(JSString key);

// Hanya penanda, tanpa kode/token: bertahan melewati `location.replace` di tab yang sama, hilang saat tab ditutup.
const _key = 'mabar.hostLinkNotice';

/// Link `#/host/` ditolak karena slot aktif berjalan (24bf): tandai supaya Beranda setelah pindah alamat menampilkan toast.
void markHostLinkNotice() {
  try {
    _set(_key.toJS, '1'.toJS);
  } catch (_) {}
}

/// Membaca lalu menghapus penanda: toast hanya sekali, tidak muncul lagi saat dimuat ulang.
bool takeHostLinkNotice() {
  try {
    final marked = _get(_key.toJS) != null;
    if (marked) _remove(_key.toJS);
    return marked;
  } catch (_) {
    return false;
  }
}
