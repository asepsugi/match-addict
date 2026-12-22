import 'dart:convert';

import 'package:hive/hive.dart';

import '../../models/models.dart';
import '../live/live_relay.dart';
import 'last_settings.dart';
import 'tournament_codec.dart';

/// Penyimpanan turnamen di device. Isinya persis yang diminta PRD bagian 5:
/// satu turnamen aktif (auto-save tiap perubahan) + satu turnamen terakhir yang
/// sudah ditutup, ditambah live score yang sedang dibagikan dari HP ini (§13).
///
/// Nilainya disimpan sebagai JSON string, bukan TypeAdapter Hive: model domain
/// jadi tidak perlu anotasi/codegen, dan format datanya bisa dites lepas dari
/// plugin. Lihat [TournamentCodec].
class TournamentStore {
  static const boxName = 'tournament';
  static const _activeKey = 'active';
  static const _lastFinishedKey = 'lastFinished';
  static const _liveKey = 'live';
  static const _liveTrashKey = 'liveTrash';
  static const _claimUndoKey = 'claimUndo';
  static const maxLiveTrash = 4;

  final Box<String>? _box;

  /// Tanpa Hive: dipakai test widget dan sebagai penyelamat kalau box gagal
  /// dibuka (disk penuh, browser mode private) — app tetap jalan, cuma tidak
  /// bertahan setelah ditutup.
  final Map<String, String> _memory = {};

  TournamentStore(Box<String> box) : _box = box;
  TournamentStore.memory() : _box = null;

  String? _read(String key) => _box == null ? _memory[key] : _box.get(key);

  Future<void> _write(String key, String? value) async {
    if (value == null) {
      _box == null ? _memory.remove(key) : await _box.delete(key);
    } else {
      _box == null ? _memory[key] = value : await _box.put(key, value);
    }
  }

  static String _settingsKey(SportType sport) => 'settings.${sport.name}';

  /// Pengaturan terakhir per olahraga; null = belum ada atau tak terbaca (logic.md §14.5).
  LastSettings? loadLastSettings(SportType sport) => LastSettings.read(_read(_settingsKey(sport)));

  /// Kegagalan tulis (disk penuh) ditelan: turnamen tetap jalan, hanya pengaturan tidak tersimpan.
  Future<void> saveLastSettings(SportType sport, LastSettings settings) async {
    final json = settings.toJson();
    // Entri yang tidak akan terbaca (nama court raksasa) tidak ditulis: yang lama tetap berlaku.
    if (LastSettings.read(json) == null) return;
    try {
      await _write(_settingsKey(sport), json);
    } catch (_) {}
  }

  ActiveTournament? loadActive() => TournamentCodec.decode(_read(_activeKey));

  ActiveTournament? loadLastFinished() => TournamentCodec.decode(_read(_lastFinishedKey));

  Future<void> saveActive(ActiveTournament active) async {
    final raw = _encodeOrNull(active);
    if (raw != null) await _write(_activeKey, raw);
  }

  /// Null = bentuk tidak bisa dibaca lagi ([TournamentCodec.encode]); simpanan sah terakhir dibiarkan, lebih baik
  /// resume ke keadaan sebelumnya daripada turnamennya hilang.
  static String? _encodeOrNull(ActiveTournament active) {
    try {
      return TournamentCodec.encode(active);
    } on UnreadableTournamentError {
      return null;
    }
  }

  /// Satu live saja: turnamen aktif, atau turnamen terakhir yang masih bisa dilanjutkan dari Beranda.
  LiveSession? loadLive() => LiveSession.fromJson(_read(_liveKey));

  Future<void> saveLive(LiveSession? session) =>
      _write(_liveKey, session == null ? null : jsonEncode(session.toJson()));

  /// Live yang harus dihapus di relay saat online (turnamen dibuang tanpa internet, logic.md §22.6). Tak terbaca =
  /// kosong; entri dengan `code` bukan 6 huruf alfabet kode atau `token` bukan 64 hex dibuang.
  List<({String code, String token})> loadLiveTrash() {
    final raw = _read(_liveTrashKey);
    if (raw == null) return const [];
    try {
      return _newest(_validTrash(jsonDecode(raw)).toList());
    } catch (_) {
      return const [];
    }
  }

  /// Hanya [maxLiveTrash] terbaru yang disimpan (daftar urut tertua → terbaru; relay menghapus sendiri setelah 3
  /// hari). Kegagalan tulis ditelan: tidak boleh menggagalkan Hapus & mulai baru.
  Future<void> saveLiveTrash(List<({String code, String token})> entries) async {
    final valid = _validTrash([
      for (final e in entries) {'code': e.code, 'token': e.token},
    ]).toList();
    final kept = _newest(valid);
    try {
      await _write(
        _liveTrashKey,
        kept.isEmpty
            ? null
            : jsonEncode([
                for (final e in kept) {'code': e.code, 'token': e.token},
              ]),
      );
    } catch (_) {}
  }

  static List<({String code, String token})> _newest(List<({String code, String token})> list) =>
      list.length > maxLiveTrash ? list.sublist(list.length - maxLiveTrash) : list;

  static final _trashCode = RegExp('^[$liveAlphabet]{6}\$');
  static final _trashToken = RegExp(r'^[0-9a-f]{64}$');

  static Iterable<({String code, String token})> _validTrash(Object? json) sync* {
    if (json is! List) return;
    for (final e in json) {
      if (e is! Map) continue;
      final code = e['code'];
      final token = e['token'];
      if (code is String && token is String && _trashCode.hasMatch(code) && _trashToken.hasMatch(token)) {
        yield (code: code, token: token);
      }
    }
  }

  /// Salinan mentah `active`/`lastFinished`/`live` sebelum klaim serah (22.8a langkah 4.1), satu `put`. Tidak
  /// ditelan: gagal tulis di sini = klaim dibatalkan.
  Future<void> saveClaimUndo(ClaimUndo undo) => _write(_claimUndoKey, jsonEncode(undo.toJson()));

  /// Null = tidak ada klaim berjalan atau isinya tak terbaca (nilai bukan string).
  ClaimUndo? loadClaimUndo() {
    final raw = _read(_claimUndoKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final values = [json['active'], json['lastFinished'], json['live']];
      if (values.any((v) => v != null && v is! String)) return null;
      return ClaimUndo(active: values[0] as String?, lastFinished: values[1] as String?, live: values[2] as String?);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearClaimUndo() => _write(_claimUndoKey, null);

  /// Kunci `claimUndo` ada, terbaca atau tidak: klaim serah terputus (22.8a langkah 6; tak terbaca = "`claim` tanpa
  /// `claimUndo`").
  bool get hasClaimUndo => _read(_claimUndoKey) != null;

  /// Salinan mentah `active`/`lastFinished`/`live` saat ini untuk [saveClaimUndo] (22.8a langkah 4.1): mentah supaya
  /// pemulihan mengembalikan byte yang sama, termasuk simpanan yang tidak bisa didecode app ini.
  ClaimUndo snapshotForClaim() =>
      ClaimUndo(active: _read(_activeKey), lastFinished: _read(_lastFinishedKey), live: _read(_liveKey));

  /// Pemulihan klaim serah dari [undo] (isi kunci `claimUndo`): tiga kunci ditulis ulang mentah, yang tadinya tidak ada
  /// dihapus, lalu `claimUndo` dihapus terakhir supaya putus di tengah pemulihan diulang boot. Tidak ditelan.
  Future<void> restoreClaimUndo(ClaimUndo undo) async {
    await _write(_activeKey, undo.active);
    await _write(_lastFinishedKey, undo.lastFinished);
    await _write(_liveKey, undo.live);
    await _write(_claimUndoKey, null);
  }

  /// Slot aktif dikosongkan tanpa arsip (serah host, logic.md 22.8a).
  Future<void> clearActive() => _write(_activeKey, null);

  /// Slot "terakhir selesai" ditulis langsung (adopsi relay 22.4a) atau dikosongkan (null, serah host 22.8a). Bentuk
  /// tak terbaca tidak ditulis, sama dengan [saveActive].
  Future<void> saveLastFinished(ActiveTournament? last) async {
    if (last == null) return _write(_lastFinishedKey, null);
    final raw = _encodeOrNull(last);
    if (raw != null) await _write(_lastFinishedKey, raw);
  }

  /// Menutup turnamen: pindah dari slot aktif ke slot "terakhir selesai".
  /// Sesuai PRD, menutup turnamen tidak menghapus hasilnya.
  Future<void> archiveActive(ActiveTournament active) async {
    final raw = _encodeOrNull(active);
    // Slot aktif hanya dikosongkan kalau hasilnya benar tersimpan; kalau tidak, turnamen kembali saat app dibuka.
    if (raw == null) return;
    await _write(_lastFinishedKey, raw);
    await _write(_activeKey, null);
  }
}

/// Salinan mentah tiga kunci Hive sebelum klaim serah; kunci yang tadinya tidak ada = null (tidak ditulis).
class ClaimUndo {
  final String? active;
  final String? lastFinished;
  final String? live;
  const ClaimUndo({this.active, this.lastFinished, this.live});

  Map<String, String> toJson() => {
    if (active != null) 'active': active!,
    if (lastFinished != null) 'lastFinished': lastFinished!,
    if (live != null) 'live': live!,
  };
}
