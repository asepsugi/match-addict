import 'dart:convert';

import 'live_relay.dart';
import 'tab_session_stub.dart' if (dart.library.js_interop) 'tab_session_web.dart' as impl;

/// Kredensial co-host di memori (22.7a): `T` dari link, `S` dari PIN benar; `S` null = belum lewat layar PIN.
class CoHostCredential {
  final String code;
  final String t;
  final String? s;
  const CoHostCredential(this.code, this.t, [this.s]);

  /// Nilai header `Authorization`: `T` saja hanya untuk cek PIN (R13), `T.S` untuk tulis dan lapor.
  String get bearer => s == null ? t : '$t.$s';

  CoHostCredential withSession(String session) => CoHostCredential(code, t, session);
}

/// Sesi tab co-host: `{t, s}` per kode live di `sessionStorage` (hilang saat tab ditutup, bukan `localStorage`
/// dan bukan Hive, I-CH4). Bukan tempat menyimpan PIN. Umur sesi dijaga relay (24 jam), bukan di sini (22.13 #32).
abstract class TabSession {
  /// Sesi web asli; di native/test = memori.
  factory TabSession.browser() => impl.browserTabSession();

  /// Null = tidak ada entri atau isinya bukan `{t, s}` berbentuk token.
  ({String t, String s})? read(String code);

  void write(String code, {required String t, required String s});

  void clear(String code);

  /// Semua entri `mabar.cohost.*` yang sah di tab ini (pelapor bendera app biasa, 22.7). Entri berbentuk salah dilewati.
  List<({String code, String t, String s})> entries();

  static String key(String code) => '$_prefix$code';

  static const _prefix = 'mabar.cohost.';
  static final _code = RegExp('^[$liveAlphabet]{6}\$');

  /// Kunci `sessionStorage` → kode live; null = bukan entri co-host.
  static String? codeOf(String key) {
    if (!key.startsWith(_prefix)) return null;
    final code = key.substring(_prefix.length);
    return _code.hasMatch(code) ? code : null;
  }

  static final _token = RegExp('^[$liveAlphabet]{20}\$');

  /// Isi entri → `{t, s}` kalau bentuknya sah; dipakai kedua implementasi supaya bentuk salah dibuang sama.
  static ({String t, String s})? decode(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final t = json['t'];
      final s = json['s'];
      if (t is! String || s is! String || !_token.hasMatch(t) || !_token.hasMatch(s)) return null;
      return (t: t, s: s);
    } catch (_) {
      return null;
    }
  }

  static String encode(String t, String s) => jsonEncode({'t': t, 's': s});
}

/// Untuk test dan app native (tidak ada tab).
class MemoryTabSession implements TabSession {
  final _entries = <String, String>{};

  @override
  ({String t, String s})? read(String code) => TabSession.decode(_entries[code]);

  @override
  void write(String code, {required String t, required String s}) => _entries[code] = TabSession.encode(t, s);

  @override
  void clear(String code) => _entries.remove(code);

  @override
  List<({String code, String t, String s})> entries() => [
    for (final code in _entries.keys)
      if (read(code) case final e?) (code: code, t: e.t, s: e.s),
  ];
}
