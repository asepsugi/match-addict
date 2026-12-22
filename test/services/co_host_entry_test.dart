import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/features/live/capabilities.dart';
import 'package:match_addict/features/live/co_host_mode.dart';
import 'package:match_addict/features/live/co_host_session.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/live_view_controller.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/co_host.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/tab_session.dart' hide CoHostCredential;
import 'package:match_addict/services/storage/co_host_store.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'co_host_fixture.dart';

/// Masuk sebagai co-host (logic.md 22.7, 22.7a; CH-7): boot `#/co/KODE-T`, `CoHostStore` baca saja, `CoHostSession`
/// (PIN, R14, Keluar), `capabilitiesProvider`, pelapor bendera. Nama test = ID PRD (22.12).

const _s129 = [SetScore(side1: 12, side2: 9)];
const _s1110 = [SetScore(side1: 11, side2: 10)];

/// Undangan baru Rina setelah Cabut (19K, PIN 3916).
const _rinaToken2 = 'R7NA2B3C4D5E6F7G8H9J';

/// IndexedDB satu browser: tiap box yang dibuka memuat salinan utuh saat dibuka dan tidak melihat tulisan tab lain
/// (Hive web, dba (c)).
class _Idb {
  final data = <String, String>{};
  _RecordingBox open() => _RecordingBox(this);
}

/// `Box` pencatat (AC-CH3): setiap `put`/`delete`/tulisan lain tercatat.
class _RecordingBox implements Box<String> {
  final _Idb idb;
  final Map<String, String> _cache;
  final writes = <String>[];
  bool closed = false;
  _RecordingBox(this.idb) : _cache = Map.of(idb.data);

  @override
  String? get(dynamic key, {String? defaultValue}) => _cache[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, String value) async {
    writes.add('put $key');
    _cache[key as String] = value;
    idb.data[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    writes.add('delete $key');
    _cache.remove(key);
    idb.data.remove(key);
  }

  @override
  Future<void> close() async => closed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    // Tulisan lain (putAll, clear, add, …) ikut tercatat supaya "nol tulisan" tidak lolos lewat jalan samping.
    writes.add('${invocation.memberName}');
    return super.noSuchMethod(invocation);
  }
}

/// HP co-host yang membuka link: container seperti `main()` mode co-host + `MabarApp`.
class _Co {
  final Phone phone;
  final _RecordingBox? box;
  final CoHostStore store;
  final MemoryTabSession tab;
  final List<String> requests;
  int homes = 0;
  _Co(this.phone, this.box, this.store, this.tab, this.requests);

  ProviderContainer get c => phone.c;
  CoHostSessionState get state => c.read(coHostSessionProvider);
  CoHostSession get session => c.read(coHostSessionProvider.notifier);
  Capabilities get caps => c.read(capabilitiesProvider);
  int get gets => requests.where((r) => r.startsWith('GET')).length;
  int get hellos => requests.where((r) => r.endsWith('/cohosts/hello')).length;
}

final _opened = <ProviderContainer>[];

_Co _openLink(
  CoHostWorld w,
  String token, {
  MemoryTabSession? tab,
  _Idb? idb,
  bool privateMode = false,
  NetMode net = NetMode.online,
}) {
  final n = Net(w.fake)..mode = net;
  final requests = <String>[];
  final client = MockClient((req) async {
    requests.add('${req.method} ${req.url.path}');
    final copy = http.Request(req.method, req.url)
      ..headers.addAll(req.headers)
      ..bodyBytes = req.bodyBytes;
    return http.Response.fromStream(await n.client.send(copy));
  });
  final db = idb ?? _Idb();
  final box = privateMode ? null : db.open();
  final store = CoHostStore(box, open: () async => db.open());
  final t = tab ?? MemoryTabSession();
  late final _Co co;
  final c = ProviderContainer(
    overrides: [
      ...coHostModeOverrides((code: garudaCode, token: token), store),
      tabSessionProvider.overrideWithValue(t),
      clockProvider.overrideWithValue(() => w.now),
      liveRelayProvider.overrideWithValue(LiveRelay(base: Uri.parse('https://relay.test'), client: client)),
      openHomeProvider.overrideWithValue(() => co.homes++),
    ],
  );
  _opened.add(c);
  // Seperti MabarApp mode co-host.
  c.listen(liveHostProvider, (_, __) {});
  c.listen(sharedSyncProvider, (_, __) {});
  c.listen(coHostSessionProvider, (_, __) {});
  co = _Co(Phone(c, n, store), box, store, t, requests);
  return co;
}

/// Turnamen milik HP itu sendiri (berjalan) di Hive browser-nya.
String _ownRunning() {
  final c = ProviderContainer();
  c.read(tournamentProvider.notifier).startIfNeeded(garudaConfig());
  final raw = TournamentCodec.encode(c.read(tournamentProvider)!);
  c.dispose();
  return raw;
}

/// Live + Rina dan Budi diundang (belum ada yang membuka link).
Future<void> _invited(CoHostWorld w, WidgetTester tester) async {
  await w.startGaruda();
  await w.invite(rinaToken, rinaPin);
  await w.invite(budiToken, budiPin);
  await w.settle(tester);
}

void main() {
  late CoHostWorld w;
  setUp(() => w = CoHostWorld());

  // Container dibuang di akhir badan test: timer ambil harus batal sebelum pemeriksaan timer `testWidgets`.
  void tw(String description, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(description, (tester) async {
        try {
          await body(tester);
        } finally {
          // Jadwal ulang provider (riverpod) yang tertunda selesai dulu.
          await tester.pump();
          for (final c in _opened) {
            c.dispose();
          }
          _opened.clear();
          w.dispose();
        }
      });

  tw('AC-CH3 Rina buka link → PIN 4831 → Jadwal: aksi kolom Co-host, Hive nol tulisan, satu pengambil', (tester) async {
    await _invited(w, tester);
    final idb = _Idb()..data['active'] = _ownRunning();
    final rina = _openLink(w, rinaToken, idb: idb);
    // Store memori: turnamen Rina sendiri tidak dimuat, sesi live HP itu tidak dibaca.
    expect(rina.phone.active, isNull);
    expect(rina.c.read(liveSessionProvider), isNull);
    await w.settle(tester);
    expect(rina.state.phase, CoHostPhase.pin);
    expect(rina.state.tournamentName, garudaName);
    expect(rina.caps.role, AppRole.viewer);

    expect(await rina.session.submitPin(rinaPin), PinResult.ok);
    await w.settle(tester);
    expect(rina.state.phase, CoHostPhase.joined);
    expect(rina.tab.read(garudaCode), isNotNull);
    expect(rina.phone.active!.tournament.id, w.host.active!.tournament.id);
    // R13 membawa bendera dari Hive HP Rina (baca saja).
    expect(w.fake.state(garudaCode)!.cohosts.first.active, isTrue);

    final caps = rina.caps;
    expect(caps.role, AppRole.coHost);
    for (final a in CoHostAction.values) {
      expect(caps.can(a), CoHostRules.allows(CoHostRole.coHost, a), reason: '$a');
    }
    expect(caps.can(CoHostAction.invite), isFalse);
    expect(caps.can(CoHostAction.stopLive), isFalse);
    expect(caps.can(CoHostAction.finishInShare), isFalse);
    expect(caps.can(CoHostAction.score), isTrue);

    // Tulis lewat relay: berhasil, tetap tanpa tulisan Hive (adoptRemote, _commit, liveSession).
    final r = await rina.phone.ctl.submitScore(rina.phone.match('Court 2').id, _s129);
    expect(r, CommitResult.saved);
    final before = rina.gets;
    await w.cycle(tester);
    expect(rina.gets - before, 1, reason: 'satu pengambil per siklus (bukan LiveViewController juga)');
    expect(rina.box!.writes, isEmpty);
    expect(idb.data.keys, ['active']);
    expect(rina.c.read(liveSessionProvider), isNull);
    // App biasa dan penonton: peran host / penonton tetap seperti 3.10.
    expect(w.host.c.read(capabilitiesProvider).role, AppRole.host);
  });

  tw('AC-CH21 muat ulang dengan sesi → R14 tanpa PIN; tab ditutup → PIN; R13 putus → fails tetap; dicabut → '
      'penonton tanpa PIN', (tester) async {
    await _invited(w, tester);
    final tab = MemoryTabSession();
    final first = _openLink(w, rinaToken, tab: tab);
    await w.settle(tester);
    expect(await first.session.submitPin(rinaPin), PinResult.ok);
    await w.settle(tester);

    // Muat ulang tab: sessionStorage tetap → R14, langsung co-host.
    final reload = _openLink(w, rinaToken, tab: tab);
    await w.settle(tester);
    expect(reload.hellos, 1);
    expect(reload.state.phase, CoHostPhase.joined);
    expect(reload.state.notice, isNull);
    expect(reload.caps.role, AppRole.coHost);

    // Tab ditutup (sessionStorage hilang) → layar PIN lagi.
    final closed = _openLink(w, rinaToken);
    await w.settle(tester);
    expect(closed.hellos, 0);
    expect(closed.state.phase, CoHostPhase.pin);

    // R13 tanpa internet: toast, isian tetap, relay tidak menghitung.
    closed.phone.net.mode = NetMode.offline;
    expect(await closed.session.submitPin('1111'), PinResult.offline);
    expect(closed.state.phase, CoHostPhase.pin);
    expect(closed.state.busy, isFalse);
    expect(w.fake.state(garudaCode)!.cohosts.first.fails, 0);
    // PIN tidak lengkap tidak dikirim.
    closed.phone.net.mode = NetMode.online;
    expect(await closed.session.submitPin('483'), PinResult.ignored);

    // Dicabut: link dibuka lagi → penonton "Akses co-host dicabut" tanpa layar PIN.
    final s = w.host.session!;
    await w.setup.revoke(s.code, s.token, 1);
    final revoked = _openLink(w, rinaToken);
    await w.settle(tester);
    expect(revoked.state.phase, CoHostPhase.joined);
    expect(revoked.state.notice, CoHostNotice.revoked);
    expect(revoked.caps.role, AppRole.viewer);
    await w.cycle(tester);
    expect(revoked.phone.view!.status, SyncStatus.revoked);
    expect(revoked.phone.active, isNotNull, reason: 'tetap diambil sebagai penonton');
    // Sesi lama dengan sesi tab: R14 403 revoked → penonton.
    final again = _openLink(w, rinaToken, tab: tab);
    await w.settle(tester);
    expect(again.state.notice, CoHostNotice.revoked);
    expect(again.caps.role, AppRole.viewer);
  });

  tw('masuk tanpa internet → 12p, dicoba lagi tiap siklus ambil; live tidak ada → tidak ditemukan', (tester) async {
    await _invited(w, tester);
    final rina = _openLink(w, rinaToken, net: NetMode.offline);
    await w.settle(tester);
    expect(rina.state.phase, CoHostPhase.noInternet);
    rina.phone.net.mode = NetMode.online;
    await w.cycle(tester);
    expect(rina.state.phase, CoHostPhase.pin);

    final unknown = _openLink(w, rinaToken);
    w.fake.lives.remove(garudaCode);
    await w.settle(tester);
    expect(unknown.state.phase, CoHostPhase.gone);
    expect(unknown.caps.role, AppRole.viewer);
  });

  tw('review CH-7: co-host/penonton tidak memulai live/undang; penonton tanpa sesi tidak menulis', (tester) async {
    await _invited(w, tester);
    final rina = _openLink(w, rinaToken);
    await w.settle(tester);
    await rina.session.submitPin(rinaPin);
    await w.settle(tester);
    // Penonton tanpa sesi tab (Budi dicabut sebelum PIN).
    final s = w.host.session!;
    await w.setup.revoke(s.code, s.token, 2);
    final budi = _openLink(w, budiToken);
    await w.settle(tester);
    expect(budi.state.notice, CoHostNotice.revoked);

    for (final (co, role) in [(rina, AppRole.coHost), (budi, AppRole.viewer)]) {
      final before = co.requests.length;
      final live = co.c.read(liveHostProvider.notifier);
      expect(await live.start(), LiveStartResult.failed);
      expect((await live.inviteCoHost()).status, CoHostInviteStatus.failed);
      await w.settle(tester);
      expect(co.requests.length, before, reason: 'nol permintaan');
      expect(co.caps.role, role);
      expect(co.c.read(liveSessionProvider), isNull);
    }

    // security #2: commit tanpa sesi → invalid tanpa PUT.
    final puts = budi.requests.where((r) => r.startsWith('PUT')).length;
    final r = await budi.phone.ctl.submitScore(budi.phone.match('Court 1').id, _s129);
    await w.settle(tester);
    expect(r, CommitResult.invalid);
    expect(budi.requests.where((r) => r.startsWith('PUT')).length, puts);
  });

  tw('AC-CH20 19K PIN: sisa n dari relay, link mati, Cabut → Undang → 3916, link lama → penonton', (tester) async {
    await _invited(w, tester);
    final budi = await w.join(budiToken, budiPin);
    final rina = _openLink(w, rinaToken);
    await w.settle(tester);
    expect(await rina.session.submitPin('4381'), PinResult.wrong);
    expect(rina.state.pinLeft, 4);
    expect(rina.state.phase, CoHostPhase.pin);
    expect(await rina.session.submitPin(rinaPin), PinResult.ok);
    await w.settle(tester);

    // 20.20 tab baru → PIN lagi → 4831; hitungan salah tetap 1.
    w.now = w.now.add(const Duration(minutes: 50));
    final rinaTab2 = _openLink(w, rinaToken);
    await w.settle(tester);
    expect(rinaTab2.state.phase, CoHostPhase.pin);
    expect(await rinaTab2.session.submitPin(rinaPin), PinResult.ok);
    expect(w.fake.state(garudaCode)!.cohosts.first.fails, 1);
    await w.settle(tester);

    // Orang lain dengan tangkapan layar link Rina.
    final other = _openLink(w, rinaToken);
    await w.settle(tester);
    for (final (pin, left) in [('1111', 3), ('1234', 2), ('0000', 1)]) {
      expect(await other.session.submitPin(pin), PinResult.wrong);
      expect(other.state.pinLeft, left);
    }
    expect(await other.session.submitPin('2580'), PinResult.dead);
    await w.settle(tester);
    expect(other.state.notice, CoHostNotice.dead);
    expect(other.caps.role, AppRole.viewer);

    // PIN benar sesudahnya tetap ditolak; tab lain langsung penonton tanpa layar PIN.
    final late = _openLink(w, rinaToken);
    await w.settle(tester);
    expect(late.state.notice, CoHostNotice.dead);

    // HP Rina baca saja ≤ 1 siklus; Budi tetap menulis; host: slot 1 mati tapi terisi.
    await w.cycle(tester);
    expect(rinaTab2.phone.view!.status, SyncStatus.dead);
    expect(rinaTab2.caps.role, AppRole.viewer);
    expect(await budi.ctl.submitScore(budi.match('Court 3').id, _s1110), CommitResult.saved);
    await w.cycle(tester);
    expect(w.host.session!.coHosts.first.dead, isTrue);
    expect(w.host.session!.coHosts.map((c) => c.slot), [1, 2]);

    // Cabut → Undang → link baru + PIN 3916 → Rina co-host lagi.
    final s = w.host.session!;
    await w.setup.revoke(s.code, s.token, 1);
    await w.cycle(tester);
    await w.invite(_rinaToken2, nextPins[0]);
    final rinaNew = _openLink(w, _rinaToken2);
    await w.settle(tester);
    expect(rinaNew.state.phase, CoHostPhase.pin);
    expect(await rinaNew.session.submitPin(nextPins[0]), PinResult.ok);
    await w.settle(tester);
    expect(rinaNew.caps.role, AppRole.coHost);

    // Link lama + 4831 → penonton.
    final old = _openLink(w, rinaToken);
    await w.settle(tester);
    expect(old.state.phase, CoHostPhase.joined);
    expect(old.state.notice, CoHostNotice.revoked);
    expect(await old.session.submitPin(rinaPin), PinResult.ignored);
  });

  tw('AC-CH20 sesi-24j: R7 setelah 24 jam → needPin → layar PIN; 4831 → sesi baru, fails tetap', (tester) async {
    await _invited(w, tester);
    final rina = _openLink(w, rinaToken);
    await w.settle(tester);
    expect(await rina.session.submitPin(rinaPin), PinResult.ok);
    await w.settle(tester);

    w.now = w.now.add(const Duration(hours: 24) - const Duration(minutes: 1));
    expect(await rina.phone.ctl.submitScore(rina.phone.match('Court 1').id, _s129), CommitResult.saved);
    w.now = w.now.add(const Duration(minutes: 2));
    final r = await rina.phone.ctl.submitScore(rina.phone.match('Court 2').id, _s129);
    expect(r, CommitResult.needPin);
    final status = rina.phone.view!.status;
    rina.session.onCommit(r);
    expect(rina.state.phase, CoHostPhase.pin);
    expect(rina.state.tournamentName, garudaName);
    expect(rina.tab.read(garudaCode), isNull);
    expect(rina.phone.view!.status, status, reason: 'needPin tidak mengubah status sync');
    expect(rina.caps.role, AppRole.viewer);

    expect(await rina.session.submitPin(rinaPin), PinResult.ok);
    await w.settle(tester);
    expect(rina.caps.role, AppRole.coHost);
    expect(w.fake.state(garudaCode)!.cohosts.first.fails, 0);
    final again = await rina.phone.ctl.submitScore(rina.phone.match('Court 2').id, _s129);
    await w.settle(tester);
    expect(again, CommitResult.saved);
    expect(rina.box!.writes, isEmpty);
  });

  tw('AC-CH22 19M Budi Keluar & mulai baru: slot lepas, rev tetap, Hive tetap, link lama penonton', (tester) async {
    await _invited(w, tester);
    final rina = _openLink(w, rinaToken);
    final budi = _openLink(w, budiToken);
    await w.settle(tester);
    await rina.session.submitPin(rinaPin);
    await budi.session.submitPin(budiPin);
    await w.cycle(tester);
    expect(w.host.session!.coHosts, hasLength(2));
    final rev = w.rev;

    // Tanpa internet: tetap co-host, entri tab tetap.
    budi.phone.net.mode = NetMode.offline;
    expect(await budi.session.leave(), LeaveResult.offline);
    expect(budi.homes, 0);
    expect(budi.tab.read(garudaCode), isNotNull);
    expect(budi.caps.role, AppRole.coHost);

    budi.phone.net.mode = NetMode.online;
    expect(await budi.session.leave(), LeaveResult.left);
    expect(budi.homes, 1);
    expect(budi.tab.read(garudaCode), isNull);
    expect(w.fake.state(garudaCode)!.cohosts.map((c) => c.slot), [1]);
    expect(budi.box!.writes, isEmpty);

    await w.cycle(tester);
    expect(w.host.session!.coHosts.map((c) => c.slot), [1]);
    expect(w.rev, rev, reason: 'data turnamen tetap');
    expect(rina.caps.role, AppRole.coHost);

    // Link Budi dibuka lagi (+ 7205) → penonton "Akses co-host dicabut", tanpa layar PIN.
    final again = _openLink(w, budiToken);
    await w.settle(tester);
    expect(again.state.notice, CoHostNotice.revoked);
    expect(again.caps.role, AppRole.viewer);

    // Rina keluar juga → HP host kembali ke mode sendiri.
    expect(await rina.session.leave(), LeaveResult.left);
    await w.cycle(tester);
    expect(w.host.session!.coHosts, isEmpty);
    expect(w.host.c.read(sharedSyncProvider), isFalse);
  });

  tw('19P pelapor bendera: app biasa dengan entri tab → R14 {active}; tanpa entri tidak ada R14 (AC-CH1)', (
    tester,
  ) async {
    await _invited(w, tester);
    final budiCo = _openLink(w, budiToken);
    await w.settle(tester);
    await budiCo.session.submitPin(budiPin);
    await w.settle(tester);
    expect(w.fake.state(garudaCode)!.cohosts.last.active, isFalse);

    // "Buka Match Addict" di tab yang sama: app biasa, sessionStorage tab itu ikut.
    ProviderContainer normal(MemoryTabSession tab, List<String> log) {
      final n = Net(w.fake);
      final c = ProviderContainer(
        overrides: [
          tabSessionProvider.overrideWithValue(tab),
          clockProvider.overrideWithValue(() => w.now),
          liveRelayProvider.overrideWithValue(
            LiveRelay(
              base: Uri.parse('https://relay.test'),
              client: MockClient((req) async {
                log.add('${req.method} ${req.url.path}');
                final copy = http.Request(req.method, req.url)
                  ..headers.addAll(req.headers)
                  ..bodyBytes = req.bodyBytes;
                return http.Response.fromStream(await n.client.send(copy));
              }),
            ),
          ),
        ],
      );
      _opened.add(c);
      c.listen(liveHostProvider, (_, __) {});
      c.listen(coHostFlagReporterProvider, (_, __) {});
      return c;
    }

    final budiLog = <String>[];
    final budiApp = normal(budiCo.tab, budiLog);
    await w.settle(tester);
    expect(budiLog.where((l) => l.endsWith('/cohosts/hello')), hasLength(1), reason: 'saat mulai');
    budiApp.read(tournamentProvider.notifier).startIfNeeded(garudaConfig());
    await w.settle(tester);
    expect(budiLog.where((l) => l.endsWith('/cohosts/hello')), hasLength(2));
    expect(w.fake.state(garudaCode)!.cohosts.last.active, isTrue);

    // Tanpa entri: tidak ada permintaan sama sekali.
    final plainLog = <String>[];
    final plain = normal(MemoryTabSession(), plainLog);
    await w.settle(tester);
    plain.read(tournamentProvider.notifier).startIfNeeded(garudaConfig());
    await w.settle(tester);
    expect(plainLog, isEmpty);

    // Slot dicabut → 403 → entri dihapus, tidak dilaporkan lagi.
    final s = w.host.session!;
    await w.setup.revoke(s.code, s.token, 2);
    budiApp.read(tournamentProvider.notifier).finishNow();
    await w.settle(tester);
    expect(budiCo.tab.read(garudaCode), isNull);
    final count = budiLog.length;
    budiApp.read(tournamentProvider.notifier).startIfNeeded(garudaConfig());
    await w.settle(tester);
    expect(budiLog, hasLength(count));
  });

  group('CoHostStore', () {
    test('U-CH25: live.code = KODE link + turnamen di slot aktif/terakhir → boot host', () async {
      final store = TournamentStore.memory();
      final c = ProviderContainer();
      c.read(tournamentProvider.notifier).startIfNeeded(garudaConfig());
      final t = c.read(tournamentProvider)!;
      c.dispose();
      final live = LiveSession(tournamentId: t.tournament.id, code: garudaCode, token: 'a' * 64);
      await store.saveLive(live);
      expect(hostsLive(store, garudaCode), isFalse, reason: 'turnamen tidak ada di HP ini');
      await store.saveActive(t);
      expect(hostsLive(store, garudaCode), isTrue);
      expect(hostsLive(store, 'ABCDEF'), isFalse, reason: 'link live lain');
      await store.saveLive(live.copyWith(claim: true));
      expect(hostsLive(store, garudaCode), isFalse, reason: 'klaim belum dikonfirmasi (CH-13)');
      await store.saveLive(live);
      await store.archiveActive(t);
      expect(hostsLive(store, garudaCode), isTrue, reason: 'slot terakhir');
    });

    test('canPromote false pada fallback memori', () {
      final memory = CoHostStore(null);
      expect(memory.canPromote, isFalse);
      expect(memory.ownHasRunning(), isFalse);
      expect(CoHostStore(_Idb().open()).canPromote, isTrue);
    });

    test('reopen melihat tulisan tab lain; store co-host tidak menulis', () async {
      final idb = _Idb();
      final box = idb.open();
      final store = CoHostStore(box, open: () async => idb.open());
      expect(store.ownHasRunning(), isFalse);
      // Tab app biasa lain di browser yang sama memulai turnamen.
      await idb.open().put('active', _ownRunning());
      expect(store.ownHasRunning(), isFalse, reason: 'box lama tidak melihat tulisan tab lain');
      await store.reopen();
      expect(box.closed, isTrue);
      expect(store.ownHasRunning(), isTrue);
      expect(store.canPromote, isTrue);

      // Semua tulisan TournamentStore dibuang; load* tetap kosong.
      final c = ProviderContainer();
      c.read(tournamentProvider.notifier).startIfNeeded(garudaConfig());
      final t = c.read(tournamentProvider)!;
      c.dispose();
      await store.saveActive(t);
      await store.archiveActive(t);
      await store.saveLastFinished(t);
      await store.saveLive(LiveSession(tournamentId: t.tournament.id, code: garudaCode, token: 'a' * 64));
      await store.saveLiveTrash([(code: garudaCode, token: 'a' * 64)]);
      await store.saveClaimUndo(const ClaimUndo(active: 'x'));
      await store.clearClaimUndo();
      await store.clearActive();
      expect(store.loadActive(), isNull);
      expect(store.loadLastFinished(), isNull);
      expect(store.loadLive(), isNull);
      expect(store.loadLiveTrash(), isEmpty);
      expect(store.loadClaimUndo(), isNull);
      expect(box.writes, isEmpty);
    });
  });

  test('penonton tidak punya aksi apa pun; liveCodeProvider → penonton', () {
    for (final a in CoHostAction.values) {
      expect(Capabilities.viewer.can(a), isFalse, reason: '$a');
    }
    final c = ProviderContainer(overrides: [liveCodeProvider.overrideWithValue(garudaCode)]);
    addTearDown(c.dispose);
    expect(c.read(capabilitiesProvider).role, AppRole.viewer);
    final plain = ProviderContainer();
    addTearDown(plain.dispose);
    expect(plain.read(capabilitiesProvider).role, AppRole.host);
  });

  test('TabSession.entries hanya entri co-host berbentuk sah', () {
    final tab = MemoryTabSession()
      ..write(garudaCode, t: rinaToken, s: budiToken)
      ..write('ABCDEF', t: budiToken, s: rinaToken);
    expect(tab.entries().map((e) => e.code), [garudaCode, 'ABCDEF']);
    tab.clear('ABCDEF');
    expect(tab.entries().single.t, rinaToken);
    expect(TabSession.codeOf('mabar.cohost.$garudaCode'), garudaCode);
    expect(TabSession.codeOf('mabar.cohost.bad'), isNull);
    expect(TabSession.codeOf('other.$garudaCode'), isNull);
  });
}
