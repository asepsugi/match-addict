import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Alfabet kode live dan token co-host (tanpa 0/O/1/I/L), sama dengan `relay/src/index.js`.
const liveAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
final _hex64 = RegExp(r'^[0-9a-f]{64}$');
final _hex16 = RegExp(r'^[0-9a-f]{16}$');
final _version = RegExp(r'^\d+\.\d+\.\d+$');
final _id4 = RegExp('^[$liveAlphabet]{4}\$');

/// Co-host yang diketahui HP host (disimpan di [LiveSession.coHosts]); `id` = 4 huruf pertama token co-host.
class CoHostRef {
  final int slot;
  final String id;
  final bool dead;
  const CoHostRef({required this.slot, required this.id, this.dead = false});

  Map<String, dynamic> toJson() => {'slot': slot, 'id': id, 'dead': dead};

  @override
  bool operator ==(Object other) => other is CoHostRef && other.slot == slot && other.id == id && other.dead == dead;

  @override
  int get hashCode => Object.hash(slot, id, dead);

  @override
  String toString() => 'CoHostRef($slot, $id, dead: $dead)';
}

/// Live yang dimulai dari HP ini (PRD §13). [code] masuk ke link penonton; [token] rahasia dan hanya
/// dipegang HP host — relay menolak kiriman tanpa token ini. Disimpan bersama turnamen di device
/// ([TournamentStore]) supaya live tetap jalan setelah app dibuka ulang.
///
/// Kunci co-host (logic.md §22.6) opsional: tanpa kunci = nilai bawaan, jadi sesi mode sendiri byte-sama 3.10.
class LiveSession {
  final String tournamentId;
  final String code;
  final String token;

  /// Kiriman terakhir yang sampai di relay ("Terkirim 20.14").
  final DateTime? sentAt;

  /// Daftar co-host terakhir dari relay; tidak kosong = mode bersama (22.1).
  final List<CoHostRef> coHosts;

  /// Salinan host di slot terakhir belum menimpa relay setelah cabut semua tanpa internet / data tidak sah.
  final bool takeover;

  /// Sesi host baru hasil serah yang belum dikonfirmasi relay (22.8a); hanya sah dengan token 64 hex.
  final bool claim;

  /// Turnamen ini jadi milik HP ini lewat klaim serah (keputusan 182): bertahan setelah WebView dimuat ulang supaya
  /// "Buka di browser" tetap benar. Terikat [tournamentId], jadi gugur sendiri saat slot aktif berganti.
  final bool promoted;

  /// Generasi DO live ini (I-CH9); null = belum diketahui.
  final String? gen;

  const LiveSession({
    required this.tournamentId,
    required this.code,
    required this.token,
    this.sentAt,
    this.coHosts = const [],
    this.takeover = false,
    this.claim = false,
    this.promoted = false,
    this.gen,
  });

  LiveSession sent(DateTime at) => copyWith(sentAt: at);

  LiveSession copyWith({
    DateTime? sentAt,
    String? token,
    List<CoHostRef>? coHosts,
    bool? takeover,
    bool? claim,
    bool? promoted,
    String? gen,
  }) => LiveSession(
    tournamentId: tournamentId,
    code: code,
    token: token ?? this.token,
    sentAt: sentAt ?? this.sentAt,
    coHosts: coHosts ?? this.coHosts,
    takeover: takeover ?? this.takeover,
    claim: claim ?? this.claim,
    promoted: promoted ?? this.promoted,
    gen: gen ?? this.gen,
  );

  Map<String, dynamic> toJson() => {
    'tournamentId': tournamentId,
    'code': code,
    'token': token,
    if (sentAt != null) 'sentAt': sentAt!.toIso8601String(),
    if (coHosts.isNotEmpty) 'coHosts': [for (final c in coHosts) c.toJson()],
    if (takeover) 'takeover': true,
    if (claim) 'claim': true,
    if (promoted) 'promoted': true,
    if (gen != null) 'gen': gen,
  };

  /// Null kalau tiga kunci lama rusak — live-nya saja yang hilang (kedaluwarsa sendiri di relay). Kunci baru
  /// dibaca per kunci: yang rusak bernilai bawaan, sesinya tidak dibuang (22.6, dba (e)).
  static LiveSession? fromJson(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final tournamentId = json['tournamentId'];
      final code = json['code'];
      final token = json['token'];
      if (tournamentId is! String || code is! String || token is! String) return null;
      final sentAt = json['sentAt'];
      final gen = json['gen'];
      return LiveSession(
        tournamentId: tournamentId,
        code: code,
        token: token,
        sentAt: sentAt is String ? DateTime.tryParse(sentAt) : null,
        coHosts: _readCoHosts(json['coHosts']),
        takeover: json['takeover'] == true,
        claim: json['claim'] == true && _hex64.hasMatch(token),
        promoted: json['promoted'] == true,
        gen: gen is String && _hex16.hasMatch(gen) ? gen : null,
      );
    } catch (_) {
      return null;
    }
  }

  static List<CoHostRef> _readCoHosts(Object? raw) {
    if (raw is! List) return const [];
    final out = <CoHostRef>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final slot = e['slot'];
      final id = e['id'];
      final dead = e['dead'];
      if (slot is! int || slot < 1 || slot > 2 || id is! String || !_id4.hasMatch(id) || dead is! bool) continue;
      if (out.any((c) => c.slot == slot)) continue;
      out.add(CoHostRef(slot: slot, id: id, dead: dead));
      if (out.length == 2) break;
    }
    return out;
  }
}

/// Status satu co-host di amplop relay (22.3); tanpa hash, PIN, maupun sesi.
class CoHostEntry {
  final int slot;
  final String id;
  final bool dead;
  final bool ready;
  final String? app;
  final bool active;
  const CoHostEntry({
    required this.slot,
    required this.id,
    required this.dead,
    required this.ready,
    required this.app,
    required this.active,
  });
}

/// Amplop baca relay (22.3). [LiveEnvelope.decode] ketat (22.5.3 langkah 1): bentuk salah = data tidak dipakai.
class LiveEnvelope {
  final int rev;
  final String payload;
  final int meta;
  final String? gen;
  final List<CoHostEntry> cohosts;
  final String? hostApp;
  final String hostKey;
  final int by;
  final int at;

  /// Slot yang sedang ditunjuk serah (belum lewat batas 20 detik); null = tidak ada.
  final int? handover;
  final int? handed;
  final ({int slot, String reason})? declined;

  const LiveEnvelope({
    required this.rev,
    required this.payload,
    required this.meta,
    required this.gen,
    required this.cohosts,
    required this.hostApp,
    required this.hostKey,
    required this.by,
    required this.at,
    required this.handover,
    required this.handed,
    required this.declined,
  });

  /// Gagal = `LiveRelayException(502)`: relay yang rusak, bukan tulisan co-host (22.5.3).
  /// `hostApp` boleh null untuk DO yang belum pernah menerima payload ber-versi.
  static LiveEnvelope decode(Object? raw) {
    try {
      final j = raw as Map<String, dynamic>;
      final rev = j['rev'];
      final meta = j['meta'];
      final gen = j['gen'];
      final by = j['by'];
      final at = j['at'];
      final hostApp = j['hostApp'];
      final hostKey = j['hostKey'];
      final payload = j['payload'];
      final cohosts = j['cohosts'];
      if (rev is! int || rev < 1 || meta is! int || meta < 0 || !_validAt(at)) _bad();
      if (gen != null && !(gen is String && _hex16.hasMatch(gen))) _bad();
      if (by is! int || by < 0 || by > 2) _bad();
      if (hostApp != null && !_validVersion(hostApp)) _bad();
      if (hostKey is! String || !RegExp(r'^[0-9a-f]{8}$').hasMatch(hostKey)) _bad();
      if (payload is! String || cohosts is! List || cohosts.length > 2) _bad();
      final entries = <CoHostEntry>[];
      for (final c in cohosts) {
        final m = c as Map<String, dynamic>;
        final slot = m['slot'];
        final id = m['id'];
        final app = m['app'];
        if (slot is! int || slot < 1 || slot > 2 || entries.any((e) => e.slot == slot)) _bad();
        if (id is! String || !_id4.hasMatch(id) || entries.any((e) => e.id == id)) _bad();
        if (m['dead'] is! bool || m['ready'] is! bool || m['active'] is! bool) _bad();
        if (app != null && !_validVersion(app)) _bad();
        entries.add(
          CoHostEntry(
            slot: slot,
            id: id,
            dead: m['dead'] as bool,
            ready: m['ready'] as bool,
            app: app as String?,
            active: m['active'] as bool,
          ),
        );
      }
      final handover = j['handover'];
      final handed = j['handed'];
      final declined = j['declined'];
      int? handoverSlot;
      if (handover != null) {
        final slot = (handover as Map<String, dynamic>)['slot'];
        if (slot is! int || slot < 1 || slot > 2) _bad();
        handoverSlot = slot;
      }
      if (handed != null && !(handed is int && handed >= 1 && handed <= 2)) _bad();
      ({int slot, String reason})? declinedOut;
      if (declined != null) {
        final d = declined as Map<String, dynamic>;
        final slot = d['slot'];
        final reason = d['reason'];
        if (slot is! int || slot < 1 || slot > 2 || (reason != 'active' && reason != 'invalid')) _bad();
        declinedOut = (slot: slot, reason: reason as String);
      }
      return LiveEnvelope(
        rev: rev,
        payload: payload,
        meta: meta,
        gen: gen as String?,
        cohosts: entries,
        hostApp: hostApp as String?,
        hostKey: hostKey,
        by: by,
        at: at,
        handover: handoverSlot,
        handed: handed as int?,
        declined: declinedOut,
      );
    } on LiveRelayException {
      rethrow;
    } catch (_) {
      _bad();
    }
  }

  static Never _bad() => throw const LiveRelayException(502);
}

/// Jam relay (ms) dalam rentang `DateTime` (±8,64·10¹⁵): di luar itu `DateTime.fromMillisecondsSinceEpoch` melempar
/// (security #4).
bool _validAt(Object? v) => v is int && v >= 0 && v <= 8640000000000000;

bool _validVersion(Object? v) => v is String && v.length <= 20 && _version.hasMatch(v);

/// Hasil [LiveRelay.fetch].
sealed class LiveFetch {
  const LiveFetch();
}

/// Salinan turnamen terbaru: [payload] = JSON [TournamentCodec], [rev] naik setiap kiriman host. [envelope] hanya
/// ada kalau fetch diminta `strict` (host/co-host); penonton tidak memeriksa kunci tambahan.
class LiveSnapshot extends LiveFetch {
  final int rev;
  final String payload;
  final LiveEnvelope? envelope;
  const LiveSnapshot(this.rev, this.payload, {this.envelope});
}

/// Belum ada kiriman baru sejak `since`.
class LiveUnchanged extends LiveFetch {
  const LiveUnchanged();
}

/// Kode salah, live dihentikan, atau terhapus setelah 3 hari tanpa perubahan.
class LiveGone extends LiveFetch {
  const LiveGone();
}

/// Relay menjawab dengan status yang tidak diharapkan (403 token salah, 404 live hilang, 5xx). [reason] = kunci
/// `reason` di body kalau ada.
class LiveRelayException implements Exception {
  final int status;
  final String? reason;
  const LiveRelayException(this.status, [this.reason]);

  @override
  String toString() => 'LiveRelayException($status${reason == null ? '' : ', $reason'})';
}

/// Penolakan relay yang punya arti bagi app (bukan error): dipetakan dari status + `reason` (22.3).
enum LiveRefusal {
  /// 401 `pin`: sesi tab tidak berlaku (terbuang atau lewat 24 jam).
  needPin,
  revoked,
  dead,

  /// 404: live tidak ada.
  gone,

  /// 409 `version` / `tournament` / `full` / `notReady` / `active`; 409 `gone` di R16 = [slotGone].
  version,
  tournament,
  full,
  notReady,
  active,
  slotGone,

  /// 413.
  tooLarge,

  /// 403 tanpa `reason`: token host salah / bukan host.
  forbidden,

  /// 410 pada R17/R18: serah tidak (lagi) ditujukan ke slot ini.
  expired,

  /// 400.
  badRequest,

  /// 401 `{left}` di R13: PIN salah.
  wrongPin,
}

/// Jawaban bertipe relay: diterima, bentrok versi (412 + amplop terbaru), atau ditolak.
sealed class LiveResult<T> {
  const LiveResult();
}

class LiveOk<T> extends LiveResult<T> {
  final T value;
  const LiveOk(this.value);
}

class LiveConflict<T> extends LiveResult<T> {
  final LiveEnvelope latest;
  const LiveConflict(this.latest);
}

class LiveRefused<T> extends LiveResult<T> {
  final LiveRefusal reason;

  /// Sisa kesempatan PIN (hanya [LiveRefusal.wrongPin]).
  final int? left;
  const LiveRefused(this.reason, {this.left});
}

/// Hasil `create`: [cohost] hanya ada kalau `coHost: true` (R2).
class LiveCreated {
  final String code;
  final String token;
  final String? gen;
  final CoHostInvite? cohost;
  final int? rev;
  final int? meta;
  const LiveCreated({required this.code, required this.token, this.gen, this.cohost, this.rev, this.meta});
}

/// Undangan co-host: token `T` dan PIN hanya dikembalikan sekali (22.2); jangan disimpan.
class CoHostInvite {
  final int slot;
  final String token;
  final String pin;
  const CoHostInvite({required this.slot, required this.token, required this.pin});
}

/// Jawaban R9: undangan + `rev`/`meta`/`gen` terbaru.
class LiveInvite {
  final CoHostInvite invite;
  final int rev;
  final int meta;
  final String? gen;
  const LiveInvite({required this.invite, required this.rev, required this.meta, required this.gen});
}

/// Klien relay live score (`relay/src/index.js`). Setiap kiriman membawa seluruh turnamen, jadi tidak ada
/// antrean perubahan: yang dikirim selalu keadaan terbaru. Error jaringan dan timeout diteruskan apa adanya.
class LiveRelay {
  /// Worker hasil `npm run deploy` di `relay/`; `--dart-define=LIVE_RELAY=http://127.0.0.1:8790` untuk
  /// `npm run dev`.
  static const url = String.fromEnvironment('LIVE_RELAY', defaultValue: 'https://mabar-live.mabar-live.workers.dev');

  /// Web Match Addict di GitHub Pages; penonton membuka `#/live/KODE` di sini.
  static const viewerBase = 'https://asepsugi.github.io/match-addict/';

  static const _timeout = Duration(seconds: 15);
  static final _code = RegExp(r'^/live/([23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6})$', caseSensitive: false);
  static final _coHost = RegExp('^/co/([$liveAlphabet]{6})-([$liveAlphabet]{20})\$', caseSensitive: false);
  static final _host = RegExp('^/host/([$liveAlphabet]{6})-([0-9a-f]{64})\$', caseSensitive: false);

  final Uri base;
  final http.Client _client;

  LiveRelay({Uri? base, http.Client? client}) : base = base ?? Uri.parse(url), _client = client ?? http.Client();

  static String link(String code) => '$viewerBase#/live/$code';

  /// Kode live di fragment URL halaman (`#/live/K7Q2MX`), huruf kecil diterima; null = bukan halaman live.
  static String? codeIn(Uri page) => _code.firstMatch(page.fragment)?.group(1)?.toUpperCase();

  /// Link co-host `#/co/K7M2QX-<T>` (22.2); dua-duanya dinormalkan ke huruf besar. Null = bukan link co-host
  /// atau bentuk salah (kode bukan 6 huruf, `T` bukan 20 huruf alfabet kode).
  static ({String code, String token})? coHostIn(Uri page) {
    final m = _coHost.firstMatch(page.fragment);
    return m == null ? null : (code: m.group(1)!.toUpperCase(), token: m.group(2)!.toUpperCase());
  }

  /// PIN tidak pernah ada di link (keputusan 171).
  static String coHostLink(String code, String token) => '$viewerBase#/co/$code-$token';

  /// Link pindah sesi host `#/host/K7M2QX-<H>` ("Buka di browser", 22.8b); `H` = token host 64 hex, dinormalkan ke huruf
  /// kecil, kode ke huruf besar. Null = bukan link host atau bentuk salah.
  static ({String code, String token})? hostIn(Uri page) {
    final m = _host.firstMatch(page.fragment);
    return m == null ? null : (code: m.group(1)!.toUpperCase(), token: m.group(2)!.toLowerCase());
  }

  /// Hanya dibuat saat "Buka di browser" diketuk, tidak pernah ditampilkan, dibagikan, atau di-QR (jebakan 22.13 #34).
  static String hostLink(String code, String token) => '$viewerBase#/host/$code-$token';

  Uri _live([String? code, Map<String, String>? query, List<String> sub = const []]) =>
      base.replace(path: code == null ? '/live' : '/live/$code${sub.map((s) => '/$s').join()}', queryParameters: query);

  /// R1; [coHost] = R2 (live baru + Co-host 1 + PIN dalam satu permintaan).
  Future<LiveCreated> create(String payload, {bool coHost = false}) async {
    final res = await _client.post(_live(null, coHost ? {'cohost': '1'} : null), body: payload).timeout(_timeout);
    if (res.statusCode != 201) throw _error(res);
    final json = _obj(_decode(res));
    final cohost = json['cohost'];
    return LiveCreated(
      code: _liveCode(json['code']),
      token: _hex(json['token'], 64),
      gen: _optGen(json['gen']),
      cohost: cohost == null ? null : _invite(_obj(cohost)),
      rev: json['rev'] == null ? null : _int(json['rev'], min: 1),
      meta: json['meta'] == null ? null : _int(json['meta']),
    );
  }

  /// R5: tulis tanpa `If-Match` = takeover host (I-CH5), dan satu-satunya jalan host 3.10.
  Future<void> push(String code, String token, String payload) async {
    final res = await _client.put(_live(code), headers: _auth(token), body: payload).timeout(_timeout);
    if (res.statusCode != 204) throw _error(res);
  }

  /// R6 (host) / R7 (co-host `T.S`): tulis bersyarat, [ifMatch] = `rev` yang diketahui penulis.
  Future<LiveResult<({int rev, int at})>> write(
    String code,
    String token,
    String payload, {
    required int ifMatch,
  }) async {
    final res = await _client
        .put(_live(code), headers: {..._auth(token), 'If-Match': '"$ifMatch"'}, body: payload)
        .timeout(_timeout);
    if (res.statusCode == 200) {
      final json = _obj(_decode(res));
      final at = json['at'];
      return LiveOk((rev: _int(json['rev'], min: 1), at: _validAt(at) ? at as int : LiveEnvelope._bad()));
    }
    return _failure(res);
  }

  Future<void> delete(String code, String token) async {
    final res = await _client.delete(_live(code), headers: _auth(token)).timeout(_timeout);
    if (res.statusCode != 204) throw _error(res);
  }

  /// [since] = `rev` yang sudah dimiliki penonton; relay menjawab kosong kalau belum berubah. [meta] (host/co-host,
  /// R4) membuat 204 hanya kalau `meta` juga sama. Tanpa header tambahan supaya browser tidak mengirim preflight
  /// CORS di setiap pengecekan. [strict] (otomatis kalau [meta] ada) = amplop didecode ketat (22.5.3 langkah 1),
  /// bentuk salah → [LiveRelayException] 502.
  Future<LiveFetch> fetch(String code, {int? since, int? meta, bool strict = false}) async {
    final query = {if (since != null) 'since': '$since', if (meta != null) 'm': '$meta'};
    final res = await _client.get(_live(code, query.isEmpty ? null : query)).timeout(_timeout);
    switch (res.statusCode) {
      case 200:
        final json = _obj(_decode(res));
        final envelope = strict || meta != null ? LiveEnvelope.decode(json) : null;
        return LiveSnapshot(_int(json['rev'], min: 1), _str(json['payload']), envelope: envelope);
      case 204:
        return const LiveUnchanged();
      case 404:
        return const LiveGone();
    }
    throw _error(res);
  }

  /// Ambil bersama host/co-host (R4): selalu ketat, amplop non-null. Null = 204 (tidak berubah); 404 = [LiveGone].
  Future<({LiveEnvelope? envelope, bool gone})> fetchShared(
    String code, {
    required int since,
    required int meta,
  }) async {
    final r = await fetch(code, since: since, meta: meta, strict: true);
    return switch (r) {
      LiveSnapshot(:final envelope) => (envelope: envelope!, gone: false),
      LiveUnchanged() => (envelope: null, gone: false),
      LiveGone() => (envelope: null, gone: true),
    };
  }

  /// R9: host mengundang. [payload] wajib kalau belum ada co-host (relay menulisnya seperti R5), selain itu kosong.
  Future<LiveResult<LiveInvite>> invite(String code, String token, {String? payload}) async {
    final res = await _client
        .post(_live(code, null, ['cohosts']), headers: _auth(token), body: payload ?? '')
        .timeout(_timeout);
    if (res.statusCode != 201) return _failure(res);
    final json = _obj(_decode(res));
    return LiveOk(
      LiveInvite(
        invite: _invite(json),
        rev: _int(json['rev'], min: 1),
        meta: _int(json['meta']),
        gen: _optGen(json['gen']),
      ),
    );
  }

  /// R10: cabut satu co-host (idempoten). Jawaban = amplop terbaru.
  Future<LiveResult<LiveEnvelope>> revoke(String code, String token, int slot) async {
    final res = await _client.delete(_live(code, null, ['cohosts', '$slot']), headers: _auth(token)).timeout(_timeout);
    return _envelope(res);
  }

  /// R11: cabut semua.
  Future<LiveResult<LiveEnvelope>> revokeAll(String code, String token) async {
    final res = await _client.delete(_live(code, null, ['cohosts']), headers: _auth(token)).timeout(_timeout);
    return _envelope(res);
  }

  /// R13: cek PIN dengan `T` saja. `LiveRefused(wrongPin, left:)` = salah, `dead` = link mati (410).
  Future<LiveResult<({String session, int slot})>> checkPin(
    String code,
    String token, {
    required String pin,
    required String app,
    required bool active,
  }) async {
    final res = await _client
        .post(
          _live(code, null, ['cohosts', 'pin']),
          headers: _auth(token),
          body: jsonEncode({'pin': pin, 'app': app, 'active': active}),
        )
        .timeout(_timeout);
    if (res.statusCode == 200) {
      final json = _obj(_decode(res));
      return LiveOk((session: _token(json['session']), slot: _slot(json['slot'])));
    }
    return _failure(res);
  }

  /// R14: co-host bersesi melapor versi app + bendera turnamen berjalan (`bearer` = `T.S`).
  Future<LiveResult<void>> hello(String code, String bearer, {required String app, required bool active}) async {
    final res = await _client
        .post(
          _live(code, null, ['cohosts', 'hello']),
          headers: _auth(bearer),
          body: jsonEncode({'app': app, 'active': active}),
        )
        .timeout(_timeout);
    return res.statusCode == 204 ? const LiveOk<void>(null) : _failure<void>(res);
  }

  /// R15: Keluar & mulai baru (co-host melepas slotnya sendiri).
  Future<LiveResult<LiveEnvelope>> leave(String code, String bearer) async {
    final res = await _client.delete(_live(code, null, ['cohosts', 'self']), headers: _auth(bearer)).timeout(_timeout);
    return _envelope(res);
  }

  /// R16: host meminta serah ke [slot]; 202 → `meta`. 409 → [LiveRefusal] `slotGone`/`dead`/`notReady`/`version`/`active`.
  Future<LiveResult<int>> handOver(String code, String token, int slot) async {
    final res = await _client
        .post(_live(code, null, ['handover']), headers: _auth(token), body: jsonEncode({'slot': slot}))
        .timeout(_timeout);
    if (res.statusCode == 202) return LiveOk(_int(_obj(_decode(res))['meta']));
    return _failure(res);
  }

  /// R17: co-host yang ditunjuk mengklaim host; [tokenHash] = SHA-256 hex token host baru.
  Future<LiveResult<({int rev, int meta, String hostKey})>> claim(
    String code,
    String bearer, {
    required int ifMatch,
    required String tokenHash,
  }) async {
    final res = await _client
        .post(
          _live(code, null, ['handover', 'claim']),
          headers: {..._auth(bearer), 'If-Match': '"$ifMatch"'},
          body: jsonEncode({'tokenHash': tokenHash}),
        )
        .timeout(_timeout);
    if (res.statusCode == 200) {
      final json = _obj(_decode(res));
      return LiveOk((rev: _int(json['rev'], min: 1), meta: _int(json['meta']), hostKey: _hex(json['hostKey'], 8)));
    }
    return _failure(res);
  }

  /// R18: co-host menolak serah (`active` = punya turnamen aktif, `invalid` = tidak bisa menerima).
  Future<LiveResult<void>> decline(String code, String bearer, {required String reason}) async {
    final res = await _client
        .post(_live(code, null, ['handover', 'decline']), headers: _auth(bearer), body: jsonEncode({'reason': reason}))
        .timeout(_timeout);
    return res.statusCode == 204 ? const LiveOk<void>(null) : _failure<void>(res);
  }

  static final _coHostBearer = RegExp('^[$liveAlphabet]{20}(\\.[$liveAlphabet]{20})?\$', caseSensitive: false);

  /// `T`/`T.S` co-host dikirim huruf besar (relay menolak huruf kecil, 22.2); token host (64 hex) apa adanya.
  static Map<String, String> _auth(String token) => {
    'Authorization': 'Bearer ${_coHostBearer.hasMatch(token) ? token.toUpperCase() : token}',
  };

  // Decode jawaban relay: bentuk tiap field dicek, selain itu `LiveRelayException(502)` (relay rusak, bukan
  // penolakan). Satu tempat supaya tidak ada `as` mentah yang melempar TypeError.
  static Object? _decode(http.Response res) {
    try {
      return jsonDecode(res.body);
    } catch (_) {
      return LiveEnvelope._bad();
    }
  }

  static Map<String, dynamic> _obj(Object? v) => v is Map<String, dynamic> ? v : LiveEnvelope._bad();
  static int _int(Object? v, {int min = 0}) => v is int && v >= min ? v : LiveEnvelope._bad();
  static String _str(Object? v) => v is String ? v : LiveEnvelope._bad();
  static int _slot(Object? v) => v is int && v >= 1 && v <= 2 ? v : LiveEnvelope._bad();
  static String _hex(Object? v, int n) =>
      v is String && RegExp('^[0-9a-f]{$n}\$').hasMatch(v) ? v : LiveEnvelope._bad();
  static String _liveCode(Object? v) =>
      v is String && RegExp('^[$liveAlphabet]{6}\$').hasMatch(v) ? v : LiveEnvelope._bad();
  static String _token(Object? v) =>
      v is String && RegExp('^[$liveAlphabet]{20}\$').hasMatch(v) ? v : LiveEnvelope._bad();
  static String? _optGen(Object? v) => v == null ? null : _hex(v, 16);

  static CoHostInvite _invite(Map<String, dynamic> j) {
    final pin = j['pin'];
    if (pin is! String || !RegExp(r'^\d{4}$').hasMatch(pin)) LiveEnvelope._bad();
    return CoHostInvite(slot: _slot(j['slot']), token: _token(j['token']), pin: pin);
  }

  static Map<String, dynamic> _body(http.Response res) {
    try {
      final json = jsonDecode(res.body);
      return json is Map<String, dynamic> ? json : const {};
    } catch (_) {
      return const {};
    }
  }

  static LiveRelayException _error(http.Response res) {
    final reason = _body(res)['reason'];
    return LiveRelayException(res.statusCode, reason is String ? reason : null);
  }

  /// 200 → amplop ketat; selain itu seperti [_failure].
  static LiveResult<LiveEnvelope> _envelope(http.Response res) {
    if (res.statusCode == 200) return LiveOk(LiveEnvelope.decode(_body(res)));
    return _failure(res);
  }

  /// Peta status + `reason` ke [LiveResult] (412 → amplop, penolakan bermakna → [LiveRefused]); sisanya
  /// (401 bentuk token, 428, 5xx, reason tak dikenal) dilempar sebagai [LiveRelayException].
  static LiveResult<T> _failure<T>(http.Response res) {
    final body = _body(res);
    final reason = body['reason'];
    LiveRefusal? refusal;
    switch (res.statusCode) {
      case 412:
        return LiveConflict(LiveEnvelope.decode(body));
      case 400:
        refusal = LiveRefusal.badRequest;
      case 401:
        if (reason == 'pin') refusal = LiveRefusal.needPin;
        final left = body['left'];
        if (left is int) return LiveRefused(LiveRefusal.wrongPin, left: left);
      case 403:
        refusal = switch (reason) {
          'revoked' => LiveRefusal.revoked,
          'dead' => LiveRefusal.dead,
          null => LiveRefusal.forbidden,
          _ => null,
        };
      case 404:
        refusal = LiveRefusal.gone;
      case 409:
        refusal = switch (reason) {
          'version' => LiveRefusal.version,
          'tournament' => LiveRefusal.tournament,
          'full' => LiveRefusal.full,
          'notReady' => LiveRefusal.notReady,
          'active' => LiveRefusal.active,
          'gone' => LiveRefusal.slotGone,
          'dead' => LiveRefusal.dead,
          _ => null,
        };
      case 410:
        refusal = reason == 'dead' ? LiveRefusal.dead : LiveRefusal.expired;
      case 413:
        refusal = LiveRefusal.tooLarge;
    }
    if (refusal == null) throw _error(res);
    return LiveRefused(refusal);
  }
}
