import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/sha256.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';

/// Co-host di DO tiruan (logic.md §22.3: `hash`, `pinHash`, `fails`, `sess`, ...).
class FakeCoHost {
  final int slot;
  final String id;
  final String hash;
  final String pinHash;
  int fails = 0;
  bool dead = false;
  List<({String h, int exp})> sess = [];
  bool ready = false;
  String? app;
  bool active = false;

  FakeCoHost({required this.slot, required this.id, required this.hash, required this.pinHash});
}

/// Isi DO tiruan di luar `token`/`rev`/`payload` (yang tetap di [FakeRelay.lives] supaya test 3.10 lama jalan).
class FakeLive {
  /// Token di `lives` saat state ini dibuat; beda = test mengganti live langsung, state dibuat ulang.
  String legacyToken;
  String tokenHash;

  /// Null = DO buatan relay 3.10 (belum pernah melewati R1/R2/R9).
  String? gen;
  int meta = 0;
  int at;
  int by = 0;
  String? hostApp;
  String? tid;
  final cohosts = <FakeCoHost>[];
  ({int slot, int until})? handover;
  int? handed;
  ({int slot, String reason})? declined;

  FakeLive({required this.legacyToken, required this.tokenHash, required this.gen, required this.at});

  String get hostKey => tokenHash.substring(0, 8);
}

/// Relay tiruan: meniru `relay/src/index.js` rute demi rute (tabel R1–R18, logic.md §22.3), diuji sendiri lewat
/// `relay/smoke.sh`. Semua handler sinkron, jadi atomik seperti DO (I-CH8). Jam relay = [clock] (sesi tab 24 jam,
/// batas serah 20 detik).
class FakeRelay {
  FakeRelay({DateTime Function()? clock}) : clock = clock ?? DateTime.now;

  DateTime Function() clock;

  final lives = <String, ({String token, int rev, String payload})>{};
  final log = <String>[];
  bool offline = false;

  /// Relay menolak payload > MAX_BYTES (W7): 413 untuk POST dan PUT.
  bool tooLarge = false;

  /// Undangan berikutnya (token `T` 20 huruf + PIN); kosong = dibuat deterministik.
  final nextInvites = <({String token, String pin})>[];

  /// Kode live R1/R2 berikutnya (fixture 19.7: `K7M2QX`); kosong = dibuat deterministik.
  final nextCodes = <String>[];

  static const maxBytes = 256 * 1024;
  static const smallBytes = 512;
  static const sessionLife = Duration(hours: 24);
  static const handoverWindow = Duration(seconds: 20);

  var _created = 0;
  var _counter = 0;
  final _states = <String, FakeLive>{};

  late final client = MockClient((req) async {
    if (offline) throw http.ClientException('tidak ada internet');
    final segments = req.url.pathSegments;
    log.add([req.method, ...segments.skip(1)].join(' '));
    if (tooLarge && (req.method == 'POST' || req.method == 'PUT')) return http.Response('', 413);
    return _handle(req, segments);
  });

  int get _now => clock().millisecondsSinceEpoch;

  /// Host lain (atau HP ini) mengirim turnamen baru ke [code].
  void hostSends(String code, String payload) {
    final live = lives[code]!;
    lives[code] = (token: live.token, rev: live.rev + 1, payload: payload);
  }

  ActiveTournament? latest(String code) => TournamentCodec.decode(lives[code]?.payload);

  /// Isi DO selain `lives`; null kalau live tidak ada.
  FakeLive? state(String code) => _state(code);

  /// DO dihapus lalu dibuat ulang dengan kode yang sama (`gen` dan token host lain): live "hilang dan kembali".
  String recreate(String code, String payload) {
    lives.remove(code);
    _states.remove(code);
    return _make(code, payload, invite: false).token;
  }

  // ---- internal -----------------------------------------------------------------------------------------

  FakeLive? _state(String code) {
    final live = lives[code];
    if (live == null) {
      _states.remove(code);
      return null;
    }
    var st = _states[code];
    if (st == null || st.legacyToken != live.token) {
      st = FakeLive(legacyToken: live.token, tokenHash: sha256Hex(live.token), gen: null, at: _now);
      _infoInto(st, live.payload);
      _states[code] = st;
    }
    return st;
  }

  String _nextToken() {
    final n = ++_counter;
    // 4 huruf pertama = n dalam basis 31, jadi id publik unik.
    var id = '';
    var rest = n;
    for (var i = 0; i < 4; i++) {
      id = liveAlphabet[rest % 31] + id;
      rest ~/= 31;
    }
    return id + [for (var i = 0; i < 16; i++) liveAlphabet[(n * 13 + i * 7) % 31]].join();
  }

  ({String token, String pin}) _nextInvite() {
    if (nextInvites.isNotEmpty) return nextInvites.removeAt(0);
    final token = _nextToken();
    return (token: token, pin: ((_counter * 7919 + 1234) % 10000).toString().padLeft(4, '0'));
  }

  String _nextSession() => [for (var i = 0; i < 20; i++) liveAlphabet[(++_counter * 17 + i * 3) % 31]].join();

  FakeCoHost _entry(int slot, ({String token, String pin}) invite) => FakeCoHost(
    slot: slot,
    id: invite.token.substring(0, 4),
    hash: sha256Hex(invite.token),
    pinHash: sha256Hex('${invite.token}:${invite.pin}'),
  );

  /// R1/R2 (dan [recreate]): live baru dengan token host 64 hex dan `gen` acak-deterministik.
  ({String code, String token, FakeLive st, ({String token, String pin})? invite}) _make(
    String code,
    String payload, {
    required bool invite,
  }) {
    final token = sha256Hex('host-$code-${++_counter}');
    lives[code] = (token: token, rev: 1, payload: payload);
    final st = FakeLive(
      legacyToken: token,
      tokenHash: sha256Hex(token),
      gen: sha256Hex('gen-$_counter').substring(0, 16),
      at: _now,
    );
    _infoInto(st, payload);
    final inv = invite ? _nextInvite() : null;
    if (inv != null) {
      st.cohosts.add(_entry(1, inv));
      st.meta = 1;
    }
    _states[code] = st;
    return (code: code, token: token, st: st, invite: inv);
  }

  static void _infoInto(FakeLive st, String payload) {
    final doc = _object(payload);
    final app = doc?['appVersion'];
    final tournament = doc?['tournament'];
    st.hostApp = app is String && RegExp(r'^\d+\.\d+\.\d+$').hasMatch(app) ? app : null;
    st.tid = tournament is Map && tournament['id'] is String ? tournament['id'] as String : null;
  }

  static Map<String, dynamic>? _object(String text) {
    try {
      final v = jsonDecode(text);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// `parsePayload` relay: objek JSON dengan `schema` angka dan `tournament` objek.
  static bool _validPayload(String text) {
    final doc = _object(text);
    return doc != null && doc['schema'] is num && doc['tournament'] is Map;
  }

  static String _majorMinor(String v) => v.split('.').take(2).join('.');

  http.Response _json(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json', 'cache-control': 'no-store'},
  );

  http.Response _reason(int status, String reason) => _json({'reason': reason}, status);

  http.Response _empty(int status) => http.Response('', status, headers: {'cache-control': 'no-store'});

  Map<String, dynamic> _envelope(String code) {
    final live = lives[code]!;
    final st = _state(code)!;
    final pending = st.handover != null && st.handover!.until > _now ? st.handover : null;
    return {
      'rev': live.rev,
      'payload': live.payload,
      'meta': st.meta,
      'gen': st.gen,
      'cohosts': [
        for (final e in st.cohosts)
          {'slot': e.slot, 'id': e.id, 'dead': e.dead, 'ready': e.ready, 'app': e.app, 'active': e.active},
      ],
      'hostApp': st.hostApp,
      'hostKey': st.hostKey,
      'by': st.by,
      'at': st.at,
      'handover': pending == null ? null : {'slot': pending.slot},
      'handed': st.handed,
      'declined': st.declined == null ? null : {'slot': st.declined!.slot, 'reason': st.declined!.reason},
    };
  }

  /// Tulisan payload host (R1, R2, R5, R6, R9 dengan payload).
  void _hostWrite(String code, FakeLive st, String payload) {
    final live = lives[code]!;
    lives[code] = (token: live.token, rev: live.rev + 1, payload: payload);
    st
      ..by = 0
      ..at = _now;
    _infoInto(st, payload);
  }

  static final _coT = RegExp('^[$liveAlphabet]{20}\$');
  static final _coTS = RegExp('^[$liveAlphabet]{20}\\.[$liveAlphabet]{20}\$');

  /// `kind`: `none` = tanpa/bentuk tidak sah (401 tanpa body, seperti `credential` relay); `co` = `T` atau `T.S`
  /// (huruf besar saja); `host` = tepat 64 hex.
  ({String kind, String bearer, String t, String? s}) _cred(http.Request req) {
    final header = req.headers['Authorization'] ?? '';
    if (!header.startsWith('Bearer ') || header.length == 7) return (kind: 'none', bearer: '', t: '', s: null);
    final bearer = header.substring(7);
    if (_coTS.hasMatch(bearer)) {
      final parts = bearer.split('.');
      return (kind: 'co', bearer: bearer, t: parts[0], s: parts[1]);
    }
    if (_coT.hasMatch(bearer)) return (kind: 'co', bearer: bearer, t: bearer, s: null);
    if (RegExp(r'^[0-9a-f]{64}$').hasMatch(bearer)) return (kind: 'host', bearer: bearer, t: '', s: null);
    return (kind: 'none', bearer: '', t: '', s: null);
  }

  /// Urutan cek R7: token aktif (403 revoked) → dead (403 dead) → sesi (401 pin).
  ({FakeCoHost? entry, http.Response? fail}) _gate(
    FakeLive st,
    ({String kind, String bearer, String t, String? s}) c, {
    bool needSession = true,
  }) {
    // Token host di rute co-host: 403 tanpa body (22.3 "cek R7 sampai sesi").
    if (c.kind != 'co') return (entry: null, fail: _empty(403));
    final hash = sha256Hex(c.t);
    final entry = st.cohosts.where((e) => e.hash == hash).firstOrNull;
    if (entry == null) return (entry: null, fail: _reason(403, 'revoked'));
    if (entry.dead) return (entry: null, fail: _reason(403, 'dead'));
    if (needSession) {
      final s = c.s;
      final now = _now;
      if (s == null || !entry.sess.any((x) => x.h == sha256Hex(s) && x.exp > now)) {
        return (entry: null, fail: _reason(401, 'pin'));
      }
    }
    return (entry: entry, fail: null);
  }

  bool _isHost(FakeLive st, ({String kind, String bearer, String t, String? s}) c) =>
      c.kind == 'host' && sha256Hex(c.bearer) == st.tokenHash;

  int? _ifMatch(http.Request req) {
    final raw = req.headers['If-Match'];
    final m = raw == null ? null : RegExp(r'^"(\d{1,15})"$').firstMatch(raw);
    return m == null ? null : int.parse(m.group(1)!);
  }

  static bool _validVersion(Object? v) => v is String && v.length <= 20 && RegExp(r'^\d+\.\d+\.\d+$').hasMatch(v);

  http.Response _handle(http.Request req, List<String> segments) {
    final m = req.method;
    if (segments.isEmpty || segments[0] != 'live') return _empty(404);
    final small =
        segments.length >= 3 && (segments[2] == 'handover' || segments.last == 'pin' || segments.last == 'hello');
    if (req.bodyBytes.length > (small ? smallBytes : maxBytes)) return _empty(413);

    if (segments.length == 1) return m == 'POST' ? _create(req) : _empty(405);
    final code = segments[1];
    final st = _state(code);
    final rest = segments.skip(2).toList();

    if (rest.isEmpty) {
      return switch (m) {
        'GET' => st == null ? _empty(404) : _get(req, code),
        'PUT' => _put(req, code, st),
        'DELETE' => _delete(req, code, st),
        _ => _empty(405),
      };
    }
    switch (rest.join('/')) {
      case 'cohosts':
        if (m == 'POST') return _invite(req, code, st);
        if (m == 'DELETE') return _revoke(req, code, st, null);
      case 'cohosts/1' || 'cohosts/2':
        if (m == 'DELETE') return _revoke(req, code, st, int.parse(rest[1]));
      case 'cohosts/self':
        if (m == 'DELETE') return _leave(req, code, st);
      case 'cohosts/pin':
        if (m == 'POST') return _pin(req, st);
      case 'cohosts/hello':
        if (m == 'POST') return _hello(req, st);
      case 'handover':
        if (m == 'POST') return _handOver(req, st);
      case 'handover/claim':
        if (m == 'POST') return _claim(req, code, st);
      case 'handover/decline':
        if (m == 'POST') return _decline(req, st);
      default:
        return _empty(404);
    }
    return _empty(405);
  }

  http.Response _create(http.Request req) {
    final cohost = req.url.queryParameters['cohost'] == '1';
    if (!_validPayload(req.body)) return _empty(400);
    final code = nextCodes.isNotEmpty ? nextCodes.removeAt(0) : 'K7Q2M${'XYZ23456789ABCDEFGHJKMNPQRSTUVW'[_created++]}';
    final made = _make(code, req.body, invite: cohost);
    final inv = made.invite;
    return _json({
      'code': code,
      'token': made.token,
      'gen': made.st.gen,
      if (inv != null) ...{
        'cohost': {'slot': 1, 'token': inv.token, 'pin': inv.pin},
        'rev': 1,
        'meta': 1,
      },
    }, 201);
  }

  http.Response _get(http.Request req, String code) {
    final live = lives[code]!;
    final st = _state(code)!;
    final q = req.url.queryParameters;
    if (q['since'] == '${live.rev}' && (q['m'] == null || q['m'] == '${st.meta}')) return _empty(204);
    return _json(_envelope(code));
  }

  /// R5/R6 (host) dan R7 (co-host). Urutan nyata relay: 401 → 428 (co-host) → 400 `If-Match` → 404 → 403 → ...
  http.Response _put(http.Request req, String code, FakeLive? st) {
    final c = _cred(req);
    if (c.kind == 'none') return _empty(401);
    final raw = req.headers['If-Match'];
    if (c.kind == 'co' && raw == null) return _empty(428);
    final expected = _ifMatch(req);
    if (raw != null && expected == null) return _empty(400);
    if (st == null) return _empty(404);
    final live = lives[code]!;

    if (c.kind == 'host') {
      if (!_isHost(st, c)) return _empty(403);
      if (!_validPayload(req.body)) return _empty(400);
      if (expected == null) {
        // R5 takeover (I-CH5): meta + 1 hanya kalau tadinya ada co-host / serah tertunda.
        final pending = st.handover != null && st.handover!.until > _now;
        final had = st.cohosts.isNotEmpty || pending;
        st.cohosts.clear();
        st.handover = null;
        if (had) st.meta++;
        _hostWrite(code, st, req.body);
        return _empty(204);
      }
      if (expected != live.rev) return _json(_envelope(code), 412);
      _hostWrite(code, st, req.body);
      return _json({'rev': lives[code]!.rev, 'at': st.at});
    }

    final g = _gate(st, c);
    if (g.fail != null) return g.fail!;
    final doc = _object(req.body);
    final app = doc?['appVersion'];
    if (doc == null || doc['tournament'] is! Map || !_validVersion(app)) return _empty(400);
    if (st.hostApp == null || st.tid == null) return _reason(409, 'tournament');
    if (_majorMinor(app as String) != _majorMinor(st.hostApp!)) return _reason(409, 'version');
    if ((doc['tournament'] as Map)['id'] != st.tid) return _reason(409, 'tournament');
    if (expected != live.rev) return _json(_envelope(code), 412);
    lives[code] = (token: live.token, rev: live.rev + 1, payload: req.body);
    st
      ..by = g.entry!.slot
      ..at = _now;
    return _json({'rev': live.rev + 1, 'at': st.at});
  }

  /// R12: 401 → 204 (DO tidak ada) → 403 → 204.
  http.Response _delete(http.Request req, String code, FakeLive? st) {
    final c = _cred(req);
    if (c.kind == 'none') return _empty(401);
    if (st == null) return _empty(204);
    if (!_isHost(st, c)) return _empty(403);
    lives.remove(code);
    _states.remove(code);
    return _empty(204);
  }

  /// Rute khusus host (R9–R11, R16): 401 → 404 → 403; null = lolos.
  http.Response? _hostOnly(http.Request req, FakeLive? st) {
    final c = _cred(req);
    if (c.kind == 'none') return _empty(401);
    if (st == null) return _empty(404);
    return _isHost(st, c) ? null : _empty(403);
  }

  http.Response _invite(http.Request req, String code, FakeLive? st) {
    final denied = _hostOnly(req, st);
    if (denied != null) return denied;
    st!;
    final slot = [1, 2].where((s) => !st.cohosts.any((e) => e.slot == s)).firstOrNull;
    if (slot == null) return _reason(409, 'full');
    final first = st.cohosts.isEmpty;
    if (first && !_validPayload(req.body)) return _empty(400);
    final inv = _nextInvite();
    st.cohosts
      ..add(_entry(slot, inv))
      ..sort((a, b) => a.slot - b.slot);
    st.meta++;
    st.gen ??= sha256Hex('gen-${++_counter}').substring(0, 16);
    if (first) _hostWrite(code, st, req.body); // sudah ada co-host: payload dan rev tidak disentuh
    return _json({
      'slot': slot,
      'token': inv.token,
      'pin': inv.pin,
      'rev': lives[code]!.rev,
      'meta': st.meta,
      'gen': st.gen,
    }, 201);
  }

  http.Response _revoke(http.Request req, String code, FakeLive? st, int? slot) {
    final denied = _hostOnly(req, st);
    if (denied != null) return denied;
    st!;
    st.cohosts.removeWhere((e) => slot == null || e.slot == slot);
    if (slot == null || st.handover?.slot == slot) st.handover = null;
    st.meta++; // selalu, juga untuk slot yang sudah kosong (CH-1 #7)
    return _json(_envelope(code));
  }

  /// R13: hanya `T` (`T.S` dan token host → 401 tanpa body) → 404 → 403 revoked → 410 dead → 400 → PIN.
  http.Response _pin(http.Request req, FakeLive? st) {
    final c = _cred(req);
    if (c.kind != 'co' || c.s != null) return _empty(401);
    if (st == null) return _empty(404);
    final hash = sha256Hex(c.t);
    final entry = st.cohosts.where((e) => e.hash == hash).firstOrNull;
    if (entry == null) return _reason(403, 'revoked');
    if (entry.dead) return _reason(410, 'dead');
    final body = _object(req.body);
    final pin = body?['pin'];
    final app = body?['app'];
    final active = body?['active'];
    if (pin is! String || !RegExp(r'^\d{4}$').hasMatch(pin) || !_validVersion(app) || active is! bool) {
      return _empty(400);
    }
    if (sha256Hex('${c.t}:$pin') == entry.pinHash) {
      final now = _now;
      final session = _nextSession();
      entry.sess = [
        ...entry.sess.where((x) => x.exp > now),
        (h: sha256Hex(session), exp: now + sessionLife.inMilliseconds),
      ];
      if (entry.sess.length > 4) entry.sess = entry.sess.sublist(entry.sess.length - 4);
      final changed = !entry.ready || entry.app != app || entry.active != active;
      entry
        ..ready = true
        ..app = app as String
        ..active = active;
      if (changed) st.meta++;
      return _json({'session': session, 'slot': entry.slot});
    }
    entry.fails++;
    if (entry.fails >= 5) {
      entry
        ..dead = true
        ..sess = [];
      if (st.handover?.slot == entry.slot) st.handover = null;
      st.meta++;
      return _reason(410, 'dead');
    }
    return _json({'left': 5 - entry.fails}, 401);
  }

  /// Rute co-host bersesi (R14, R15, R18): 401 → 404 → cek R7 sampai sesi.
  ({FakeCoHost? entry, http.Response? fail}) _session(http.Request req, FakeLive? st) {
    final c = _cred(req);
    if (c.kind == 'none') return (entry: null, fail: _empty(401));
    if (st == null) return (entry: null, fail: _empty(404));
    return _gate(st, c);
  }

  http.Response _hello(http.Request req, FakeLive? st) {
    final g = _session(req, st);
    if (g.fail != null) return g.fail!;
    final body = _object(req.body);
    final app = body?['app'];
    final active = body?['active'];
    if (!_validVersion(app) || active is! bool) return _empty(400);
    final changed = g.entry!.app != app || g.entry!.active != active;
    if (changed) {
      g.entry!
        ..app = app as String
        ..active = active;
      st!.meta++; // tanpa perubahan tidak ada tulisan (CH-1 #8)
    }
    return _empty(204);
  }

  http.Response _leave(http.Request req, String code, FakeLive? st) {
    final g = _session(req, st);
    if (g.fail != null) return g.fail!;
    st!.cohosts.remove(g.entry);
    if (st.handover?.slot == g.entry!.slot) st.handover = null;
    st.meta++;
    return _json(_envelope(code));
  }

  /// R16: 401 → 404 → 403 → 400 (`slot` bukan angka 1/2) → 409 → 202.
  http.Response _handOver(http.Request req, FakeLive? st) {
    final denied = _hostOnly(req, st);
    if (denied != null) return denied;
    st!;
    final slot = _object(req.body)?['slot'];
    if (slot is! int || slot < 1 || slot > 2) return _empty(400);
    final entry = st.cohosts.where((e) => e.slot == slot).firstOrNull;
    if (entry == null) return _reason(409, 'gone');
    if (entry.dead) return _reason(409, 'dead');
    if (!entry.ready) return _reason(409, 'notReady');
    if (entry.app == null || st.hostApp == null || _majorMinor(entry.app!) != _majorMinor(st.hostApp!)) {
      return _reason(409, 'version');
    }
    if (entry.active) return _reason(409, 'active');
    st
      ..handover = (slot: slot, until: _now + handoverWindow.inMilliseconds)
      ..declined = null;
    st.meta++;
    return _json({'meta': st.meta}, 202);
  }

  /// R17: 401 → 428 → 400 `tokenHash` → 400 `If-Match` → 404 → 400 prefiks = `hostKey` → cek R7 sampai sesi →
  /// 410 expired → 412 → 200. `rev`, payload, dan `at` tidak disentuh.
  http.Response _claim(http.Request req, String code, FakeLive? st) {
    final c = _cred(req);
    if (c.kind == 'none') return _empty(401);
    if (req.headers['If-Match'] == null) return _empty(428);
    final hash = _object(req.body)?['tokenHash'];
    if (hash is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) return _empty(400);
    final expected = _ifMatch(req);
    if (expected == null) return _empty(400);
    if (st == null) return _empty(404);
    if (hash.substring(0, 8) == st.hostKey) return _empty(400);
    final g = _gate(st, c);
    if (g.fail != null) return g.fail!;
    final h = st.handover;
    if (h == null || h.until <= _now || h.slot != g.entry!.slot) return _reason(410, 'expired');
    final live = lives[code]!;
    if (expected != live.rev) return _json(_envelope(code), 412);
    // Satu perubahan: kunci host berganti, slot penerima hilang (I-CH6).
    st
      ..tokenHash = hash
      ..handed = g.entry!.slot
      ..handover = null;
    st.meta++;
    st.cohosts.remove(g.entry);
    // Token host lama tidak berlaku lagi; yang baru hanya dikenal lewat hash-nya.
    lives[code] = (token: 'diserahkan-$hash', rev: live.rev, payload: live.payload);
    st.legacyToken = 'diserahkan-$hash';
    return _json({'rev': live.rev, 'meta': st.meta, 'hostKey': st.hostKey});
  }

  /// R18: 401 → 404 → cek R7 sampai sesi → 400 → 410 expired → 204.
  http.Response _decline(http.Request req, FakeLive? st) {
    final g = _session(req, st);
    if (g.fail != null) return g.fail!;
    final reason = _object(req.body)?['reason'];
    if (reason != 'active' && reason != 'invalid') return _empty(400);
    final h = st!.handover;
    if (h == null || h.until <= _now || h.slot != g.entry!.slot) return _reason(410, 'expired');
    st
      ..handover = null
      ..declined = (slot: g.entry!.slot, reason: reason as String);
    st.meta++;
    if (reason == 'active') g.entry!.active = true;
    return _empty(204);
  }
}
