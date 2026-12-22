import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/live/sha256.dart';
import 'package:match_addict/services/live/tab_session.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'fake_relay.dart';

/// Klien relay Co-host (logic.md §22.2, 22.3, 22.5.3 langkah 1, 22.6, 22.7a) terhadap [FakeRelay] yang meniru
/// tabel R1–R18; nama test = ID PRD / spec 22.12.
const _tRina = '4HTW9RK7M2QXPV3NZB8D';
const _tBudi = '9KQPXD2M7ZRV4HNB38WE';
const _hostApp = '3.11.0';

String _payload({String id = 't-garuda', String app = _hostApp, int n = 0}) => jsonEncode({
  'schema': 2,
  'appVersion': app,
  'tournament': {'id': id},
  'n': n,
});

Map<String, dynamic> _envelope({Map<String, dynamic>? patch}) => {
  'rev': 3,
  'payload': '{}',
  'meta': 2,
  'gen': 'a1b2c3d4e5f60718',
  'cohosts': [
    {'slot': 1, 'id': '4HTW', 'dead': false, 'ready': true, 'app': '3.11.0', 'active': false},
  ],
  'hostApp': '3.11.0',
  'hostKey': 'deadbeef',
  'by': 1,
  'at': 1700000000000,
  'handover': {'slot': 1},
  'handed': 2,
  'declined': {'slot': 1, 'reason': 'active'},
  ...?patch,
};

void main() {
  late DateTime now;
  late FakeRelay fake;
  late LiveRelay relay;
  late LiveCreated live;
  late String rinaBearer;

  setUp(() {
    now = DateTime.utc(2026, 12, 11, 12, 30);
    fake = FakeRelay(clock: () => now);
    relay = LiveRelay(base: Uri.parse('https://relay.test'), client: fake.client);
  });

  Future<T> ok<T>(Future<LiveResult<T>> f) async => ((await f) as LiveOk<T>).value;

  Future<void> start({bool coHost = true}) async {
    fake.nextInvites.add((token: _tRina, pin: '4831'));
    fake.nextInvites.add((token: _tBudi, pin: '7205'));
    live = await relay.create(_payload(), coHost: coHost);
  }

  /// Rina masuk: PIN benar → sesi `T.S`.
  Future<String> signIn(String t, String pin, {String app = _hostApp, bool active = false}) async {
    final r = await ok(relay.checkPin(live.code, t, pin: pin, app: app, active: active));
    return '$t.${r.session}';
  }

  /// Rina (slot 1) dan Budi (slot 2) sudah masuk; `rinaBearer` terisi.
  Future<void> twoSigned() async {
    await start();
    await ok(relay.invite(live.code, live.token));
    rinaBearer = await signIn(_tRina, '4831');
    await signIn(_tBudi, '7205'); // Budi ready
  }

  group('sha256Hex', () {
    test('vektor FIPS 180-4', () {
      expect(sha256Hex(''), 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
      expect(sha256Hex('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(
        sha256Hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
      // Vektor dari `shasum -a 256` (T:PIN seperti pinHash relay).
      expect(
        sha256Hex('4HTW9RK7M2QXPV3NZB8D:4831'),
        'b63acbe125e0abc47fb0925f3ad1ec395d7d8fc42489202f654a968f9f8b628d',
      );
    });
  });

  group('link co-host', () {
    test('coHostIn: huruf kecil dinormalkan, bentuk salah null', () {
      final link = LiveRelay.coHostLink('K7M2QX', _tRina);
      expect(link, 'https://asepsugi.github.io/match-addict/#/co/K7M2QX-$_tRina');
      expect(LiveRelay.coHostIn(Uri.parse(link)), (code: 'K7M2QX', token: _tRina));
      expect(LiveRelay.coHostIn(Uri.parse(link.toLowerCase())), (code: 'K7M2QX', token: _tRina));
      for (final bad in [
        'K7M2QX-${_tRina.substring(0, 19)}', // T 19
        'K7M2QX-${_tRina}A', // T 21
        'K7M2QX-${_tRina.substring(0, 19)}0', // 0 bukan alfabet
        'K7M2Q-$_tRina',
        'K7M2QX$_tRina',
        'K7M2QX-$_tRina.$_tBudi',
      ]) {
        expect(LiveRelay.coHostIn(Uri.parse('https://asepsugi.github.io/match-addict/#/co/$bad')), isNull, reason: bad);
      }
      expect(LiveRelay.coHostIn(Uri.parse('https://asepsugi.github.io/match-addict/#/live/K7M2QX')), isNull);
      // Link penonton tetap hanya `#/live/…`.
      expect(LiveRelay.codeIn(Uri.parse(link)), isNull);
    });
  });

  group('LiveSession', () {
    const fixture310 = '{"tournamentId":"t1","code":"K7Q2MX","token":"rahasia","sentAt":"2026-12-10T19:30:00.000"}';
    final token = 'a' * 64;
    String json(Map<String, Object?> extra, {String t = 'rahasia'}) =>
        jsonEncode({'tournamentId': 't1', 'code': 'K7Q2MX', 'token': t, ...extra});

    test('fixture 3.10: terbaca, mode sendiri, toJson byte-sama', () {
      final s = LiveSession.fromJson(fixture310)!;
      expect((s.tournamentId, s.code, s.token), ('t1', 'K7Q2MX', 'rahasia'));
      expect(s.coHosts, isEmpty);
      expect((s.takeover, s.claim, s.gen), (false, false, null));
      expect(jsonEncode(s.toJson()), fixture310);
      expect(jsonEncode(s.sent(DateTime.parse('2026-12-10T19:30:00')).toJson()), fixture310);
    });

    test('3.11 penuh round trip, sent() menjaga kunci co-host', () {
      final full = LiveSession(
        tournamentId: 't1',
        code: 'K7M2QX',
        token: token,
        coHosts: const [
          CoHostRef(slot: 1, id: '4HTW'),
          CoHostRef(slot: 2, id: '9KQP', dead: true),
        ],
        takeover: true,
        claim: true,
        gen: 'a1b2c3d4e5f60718',
      );
      final back = LiveSession.fromJson(jsonEncode(full.toJson()))!;
      expect(back.coHosts, full.coHosts);
      expect((back.takeover, back.claim, back.gen), (true, true, 'a1b2c3d4e5f60718'));
      final sent = back.sent(DateTime(2026, 12, 11));
      expect((sent.coHosts, sent.takeover, sent.claim, sent.gen), (back.coHosts, true, true, back.gen));
    });

    test('kunci baru rusak satu per satu → bawaan, sesi tidak dibuang', () {
      expect(LiveSession.fromJson(json({'coHosts': 'x'}))!.coHosts, isEmpty);
      expect(LiveSession.fromJson(json({'takeover': 'ya'}))!.takeover, false);
      expect(LiveSession.fromJson(json({'claim': 1}, t: token))!.claim, false);
      for (final gen in ['ABCDEF0123456789', 'a1b2c3', 12, null]) {
        expect(LiveSession.fromJson(json({'gen': gen}))!.gen, isNull, reason: '$gen');
      }
      expect(LiveSession.fromJson(json({'sentAt': 'bukan tanggal'}))!.sentAt, isNull);
      // Satu kunci rusak tidak menjatuhkan kunci lain.
      final s = LiveSession.fromJson(json({'takeover': 'ya', 'gen': 'a1b2c3d4e5f60718'}))!;
      expect((s.takeover, s.gen), (false, 'a1b2c3d4e5f60718'));
    });

    test('claim: true hanya berlaku dengan token 64 hex', () {
      expect(LiveSession.fromJson(json({'claim': true}))!.claim, false);
      expect(LiveSession.fromJson(json({'claim': true}, t: token))!.claim, true);
      expect(LiveSession.fromJson(json({'claim': true}, t: 'A' * 64))!.claim, false);
    });

    test('entri coHosts rusak dibuang satu per satu, slot kembar → yang pertama, maksimum 2', () {
      final s = LiveSession.fromJson(
        json({
          'coHosts': [
            {'slot': 0, 'id': '4HTW', 'dead': false},
            {'slot': 1, 'id': '4htw', 'dead': false}, // huruf kecil bukan alfabet kode
            {'slot': 1, 'id': '4HT', 'dead': false},
            {'slot': 1, 'id': '4HTW', 'dead': 'x'},
            'bukan map',
            {'slot': 1, 'id': '4HTW', 'dead': false},
            {'slot': 1, 'id': '9KQP', 'dead': true}, // kembar
            {'slot': 2, 'id': '9KQP', 'dead': true},
            {'slot': 3, 'id': 'ZZZZ', 'dead': false},
          ],
        }),
      )!;
      expect(s.coHosts, const [CoHostRef(slot: 1, id: '4HTW'), CoHostRef(slot: 2, id: '9KQP', dead: true)]);
    });

    test('tiga kunci lama rusak → null', () {
      expect(LiveSession.fromJson(null), isNull);
      expect(LiveSession.fromJson('bukan json'), isNull);
      expect(LiveSession.fromJson('[]'), isNull);
      for (final k in ['tournamentId', 'code', 'token']) {
        final m = jsonDecode(fixture310) as Map<String, dynamic>;
        expect(LiveSession.fromJson(jsonEncode({...m, k: 7})), isNull, reason: k);
        expect(LiveSession.fromJson(jsonEncode({...m}..remove(k))), isNull, reason: '$k hilang');
      }
    });
  });

  group('TournamentStore liveTrash / claimUndo', () {
    final t1 = '1' * 64;
    final t2 = 'b' * 64;
    ({String code, String token}) e(String code, String token) => (code: code, token: token);

    test('liveTrash: 4 terbaru, entri bentuk salah dibuang, rusak = []', () async {
      final store = TournamentStore.memory();
      expect(store.loadLiveTrash(), isEmpty);
      await store.saveLiveTrash([
        for (final c in ['K7M2QA', 'K7M2QB', 'K7M2QC', 'K7M2QD', 'K7M2QE']) e(c, t1),
      ]);
      expect([for (final x in store.loadLiveTrash()) x.code], ['K7M2QB', 'K7M2QC', 'K7M2QD', 'K7M2QE']);

      await store.saveLiveTrash([
        e('K7M2Q0', t1),
        e('K7M2Q', t1),
        e('K7M2QA', 'pendek'),
        e('K7M2QA', 'B' * 64),
        e('K7M2QF', t2),
      ]);
      expect(store.loadLiveTrash(), [e('K7M2QF', t2)]);
      await store.saveLiveTrash(const []);
      expect(store.loadLiveTrash(), isEmpty);
    });

    test('liveTrash rusak di simpanan = [] / entri salah dibuang saat dibaca', () async {
      final box = _MapBox({'liveTrash': 'bukan json'});
      final store = TournamentStore(box);
      expect(store.loadLiveTrash(), isEmpty);
      box.data['liveTrash'] = '{"a":1}';
      expect(store.loadLiveTrash(), isEmpty);
      box.data['liveTrash'] = jsonEncode([
        {'code': 'K7M2QA', 'token': t1},
        {'code': 'k7m2qa', 'token': t1},
        {'code': 'K7M2QB'},
        7,
        {'code': 'K7M2QC', 'token': t2},
      ]);
      expect(store.loadLiveTrash(), [e('K7M2QA', t1), e('K7M2QC', t2)]);
    });

    test('liveTrash: gagal tulis ditelan', () async {
      final store = TournamentStore(_MapBox({}, failWrites: true));
      await store.saveLiveTrash([e('K7M2QA', t1)]);
    });

    test('claimUndo: round trip mentah, kunci yang tidak ada tidak ditulis, clear', () async {
      final box = _MapBox({});
      final store = TournamentStore(box);
      expect(store.loadClaimUndo(), isNull);
      const raw = '{"x":"  spasi  \\n unik"}';
      await store.saveClaimUndo(const ClaimUndo(active: raw, live: '{"live":1}'));
      expect(jsonDecode(box.data['claimUndo']!), {'active': raw, 'live': '{"live":1}'});
      final back = store.loadClaimUndo()!;
      expect((back.active, back.lastFinished, back.live), (raw, null, '{"live":1}'));
      await store.clearClaimUndo();
      expect(store.loadClaimUndo(), isNull);
      expect(box.data.containsKey('claimUndo'), isFalse);

      // Tanpa satu pun kunci (HP co-host baru) tetap = klaim berjalan.
      await store.saveClaimUndo(const ClaimUndo());
      final empty = store.loadClaimUndo()!;
      expect((empty.active, empty.lastFinished, empty.live), (null, null, null));
    });

    test('claimUndo: gagal tulis tidak ditelan; isi bukan string → null', () async {
      await expectLater(
        TournamentStore(_MapBox({}, failWrites: true)).saveClaimUndo(const ClaimUndo(active: 'x')),
        throwsA(anything),
      );
      final box = _MapBox({'claimUndo': '{"active":5}'});
      expect(TournamentStore(box).loadClaimUndo(), isNull);
      box.data['claimUndo'] = '[]';
      expect(TournamentStore(box).loadClaimUndo(), isNull);
      box.data['claimUndo'] = 'x';
      expect(TournamentStore(box).loadClaimUndo(), isNull);
    });
  });

  group('TabSession', () {
    test('memori: tulis, baca, hapus; bentuk salah = tidak ada; header T vs T.S', () {
      final tab = MemoryTabSession();
      expect(tab.read('K7M2QX'), isNull);
      tab.write('K7M2QX', t: _tRina, s: _tBudi);
      expect(tab.read('K7M2QX'), (t: _tRina, s: _tBudi));
      expect(tab.read('K7M2QY'), isNull);
      tab.clear('K7M2QX');
      expect(tab.read('K7M2QX'), isNull);
      expect(TabSession.key('K7M2QX'), 'mabar.cohost.K7M2QX');
      expect(TabSession.decode('{"t":"abc","s":"$_tBudi"}'), isNull);
      expect(TabSession.decode('{"t":"$_tRina"}'), isNull);
      expect(TabSession.decode('x'), isNull);
      // PIN tidak pernah ikut ke penyimpanan.
      expect(TabSession.encode(_tRina, _tBudi), isNot(contains('4831')));
      expect(const CoHostCredential('K7M2QX', _tRina).bearer, _tRina);
      expect(const CoHostCredential('K7M2QX', _tRina).withSession(_tBudi).bearer, '$_tRina.$_tBudi');
    });

    test('browser(): di VM = memori yang berfungsi', () {
      final tab = TabSession.browser();
      tab.write('K7M2QX', t: _tRina, s: _tBudi);
      expect(tab.read('K7M2QX'), (t: _tRina, s: _tBudi));
    });
  });

  group('amplop ketat (22.5.3 langkah 1)', () {
    Future<LiveFetch> fetchWith(Map<String, dynamic> body, {Map<String, dynamic>? patch}) {
      final client = MockClient((_) async => http.Response(jsonEncode(body), 200));
      return LiveRelay(base: Uri.parse('https://relay.test'), client: client).fetch('K7M2QX', since: 1, meta: 0);
    }

    test('amplop sah terbaca penuh', () async {
      final snap = await fetchWith(_envelope()) as LiveSnapshot;
      final env = snap.envelope!;
      expect(
        (env.rev, env.meta, env.gen, env.hostApp, env.hostKey, env.by, env.at),
        (3, 2, 'a1b2c3d4e5f60718', '3.11.0', 'deadbeef', 1, 1700000000000),
      );
      expect((env.handover, env.handed, env.declined), (1, 2, (slot: 1, reason: 'active')));
      expect(env.cohosts.single.id, '4HTW');
      expect(env.cohosts.single.ready, true);
      // DO lama: gen/hostApp/handover/handed/declined null boleh.
      final old =
          await fetchWith(
                _envelope(
                  patch: {
                    'gen': null,
                    'hostApp': null,
                    'handover': null,
                    'handed': null,
                    'declined': null,
                    'cohosts': [],
                  },
                ),
              )
              as LiveSnapshot;
      expect((old.envelope!.gen, old.envelope!.hostApp, old.envelope!.handover), (null, null, null));
    });

    test('amplop jahat S4: setiap bentuk salah → LiveRelayException(502)', () async {
      final bad = <String, Map<String, dynamic>>{
        'rev 0': {'rev': 0},
        'rev string': {'rev': '3'},
        'meta negatif': {'meta': -1},
        'at null': {'at': null},
        'gen 15 hex': {'gen': 'a1b2c3d4e5f6071'},
        'gen huruf besar': {'gen': 'A1B2C3D4E5F60718'},
        'gen angka': {'gen': 5},
        'by 3': {'by': 3},
        'by -1': {'by': -1},
        'hostApp bukan versi': {'hostApp': '3.11'},
        'hostApp 21 karakter': {'hostApp': '3.11.${'1' * 16}'},
        'hostKey 7 hex': {'hostKey': 'deadbee'},
        'hostKey huruf besar': {'hostKey': 'DEADBEEF'},
        'hostKey null': {'hostKey': null},
        'payload bukan string': {
          'payload': {'a': 1},
        },
        'cohosts bukan list': {'cohosts': 'x'},
        'cohosts 3': {
          'cohosts': [for (var i = 0; i < 3; i++) _envelope()['cohosts'][0]],
        },
        'slot 3': {
          'cohosts': [
            {'slot': 3, 'id': '4HTW', 'dead': false, 'ready': true, 'app': null, 'active': false},
          ],
        },
        'slot kembar': {
          'cohosts': [
            {'slot': 1, 'id': '4HTW', 'dead': false, 'ready': true, 'app': null, 'active': false},
            {'slot': 1, 'id': '9KQP', 'dead': false, 'ready': true, 'app': null, 'active': false},
          ],
        },
        'id kembar': {
          'cohosts': [
            {'slot': 1, 'id': '4HTW', 'dead': false, 'ready': true, 'app': null, 'active': false},
            {'slot': 2, 'id': '4HTW', 'dead': false, 'ready': true, 'app': null, 'active': false},
          ],
        },
        'id 5 huruf': {
          'cohosts': [
            {'slot': 1, 'id': '4HTW9', 'dead': false, 'ready': true, 'app': null, 'active': false},
          ],
        },
        'id angka 0': {
          'cohosts': [
            {'slot': 1, 'id': '4HT0', 'dead': false, 'ready': true, 'app': null, 'active': false},
          ],
        },
        'dead bukan bool': {
          'cohosts': [
            {'slot': 1, 'id': '4HTW', 'dead': 0, 'ready': true, 'app': null, 'active': false},
          ],
        },
        'app co-host salah': {
          'cohosts': [
            {'slot': 1, 'id': '4HTW', 'dead': false, 'ready': true, 'app': 'x', 'active': false},
          ],
        },
        'handover slot 0': {
          'handover': {'slot': 0},
        },
        'handover bukan map': {'handover': 1},
        'handover tanpa slot': {'handover': <String, dynamic>{}},
        'handed 3': {'handed': 3},
        'handed string': {'handed': '1'},
        'declined reason lain': {
          'declined': {'slot': 1, 'reason': 'tidak'},
        },
        'declined slot string': {
          'declined': {'slot': '1', 'reason': 'active'},
        },
        'declined bukan map': {'declined': []},
      };
      for (final entry in bad.entries) {
        await expectLater(
          fetchWith(_envelope(patch: entry.value)),
          throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 502)),
          reason: entry.key,
        );
      }
      for (final key in ['rev', 'meta', 'cohosts', 'hostKey', 'by', 'at', 'payload']) {
        await expectLater(
          fetchWith(_envelope()..remove(key)),
          throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 502)),
          reason: 'tanpa $key',
        );
      }
    });

    test('penonton tanpa meta/strict: kunci tambahan rusak tidak mengganggu', () async {
      final client = MockClient((_) async => http.Response(jsonEncode({..._envelope(), 'by': 99}), 200));
      final viewer = LiveRelay(base: Uri.parse('https://relay.test'), client: client);
      final snap = await viewer.fetch('K7M2QX') as LiveSnapshot;
      expect((snap.rev, snap.envelope), (3, null));
      await expectLater(viewer.fetch('K7M2QX', strict: true), throwsA(isA<LiveRelayException>()));
    });

    test('412 dengan amplop rusak = LiveRelayException(502)', () async {
      final client = MockClient((_) async => http.Response(jsonEncode({'rev': 'x'}), 412));
      final r = LiveRelay(base: Uri.parse('https://relay.test'), client: client);
      await expectLater(
        r.write('K7M2QX', _tRina, '{}', ifMatch: 3),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 502)),
      );
    });
  });

  group('AC-CH2 undang', () {
    test('live mati → R2: kode baru + slot 1 + PIN + gen; link tanpa PIN', () async {
      await start();
      expect(live.code, 'K7Q2MX');
      expect(live.token, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(live.gen, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect((live.cohost!.slot, live.cohost!.token, live.cohost!.pin), (1, _tRina, '4831'));
      expect((live.rev, live.meta), (1, 1));
      expect(LiveRelay.coHostLink(live.code, live.cohost!.token), isNot(contains('4831')));
    });

    test('tanpa coHost = R1 seperti 3.10 (gen ikut, tanpa co-host)', () async {
      await start(coHost: false);
      expect(live.cohost, isNull);
      expect(live.gen, isNotNull);
      final env = (await relay.fetch(live.code, meta: 0) as LiveSnapshot).envelope!;
      expect(env.cohosts, isEmpty);
      expect((env.gen, env.hostApp, env.hostKey), (live.gen, _hostApp, sha256Hex(live.token).substring(0, 8)));
    });

    test('live menyala → R9 dengan payload (belum ada co-host) lalu tanpa body; gen DO lama diisi R9', () async {
      await start(coHost: false);
      final first = await ok(relay.invite(live.code, live.token, payload: _payload(n: 1)));
      expect((first.invite.slot, first.invite.token, first.invite.pin), (1, _tRina, '4831'));
      expect((first.rev, first.meta, first.gen), (2, 1, live.gen));
      final second = await ok(relay.invite(live.code, live.token));
      expect((second.invite.slot, second.rev, second.meta), (2, 2, 2)); // payload tidak disentuh
      // Penuh → LiveRefused(full); tanpa payload saat belum ada co-host → badRequest.
      expect(((await relay.invite(live.code, live.token)) as LiveRefused).reason, LiveRefusal.full);
      await relay.revokeAll(live.code, live.token);
      expect(((await relay.invite(live.code, live.token)) as LiveRefused).reason, LiveRefusal.badRequest);

      // DO buatan relay 3.10 (tanpa gen): R9 membuat dan menyimpannya.
      fake.lives['K7Q2MY'] = (
        token: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        rev: 4,
        payload: _payload(),
      );
      expect((fake.state('K7Q2MY')!.gen), isNull);
      final old = await ok(
        relay.invite('K7Q2MY', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', payload: _payload()),
      );
      expect(old.gen, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(fake.state('K7Q2MY')!.gen, old.gen);
    });

    test('jaringan putus: tidak ada yang berubah', () async {
      fake.offline = true;
      await expectLater(relay.create(_payload(), coHost: true), throwsA(isA<http.ClientException>()));
      expect(fake.lives, isEmpty);
    });

    test('gagal 413 pada R2 dilempar sebagai LiveRelayException', () async {
      fake.tooLarge = true;
      await expectLater(
        relay.create(_payload(), coHost: true),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 413)),
      );
    });
  });

  group('PIN dan sesi (AC-CH20, AC-CH21)', () {
    test('AC-CH20 19K: salah → left, benar → sesi, 5 salah → dead, cabut → undang → PIN baru', () async {
      await start();
      final c = live.code;
      LiveRefused<({String session, int slot})> wrong(LiveResult<({String session, int slot})> r) =>
          r as LiveRefused<({String session, int slot})>;
      Future<LiveResult<({String session, int slot})>> pin(String p) =>
          relay.checkPin(c, _tRina, pin: p, app: _hostApp, active: false);

      var r = wrong(await pin('4381'));
      expect((r.reason, r.left), (LiveRefusal.wrongPin, 4));
      final good = await ok(pin('4831'));
      expect(good.slot, 1);
      expect(fake.state(c)!.cohosts.first.fails, 1); // PIN benar tidak mereset
      await ok(pin('4831')); // tab baru
      expect(fake.state(c)!.cohosts.first.fails, 1);
      expect(
        [
          for (final p in ['1111', '1234', '0000']) wrong(await pin(p)).left,
        ],
        [3, 2, 1],
      );
      r = wrong(await pin('2580'));
      expect(r.reason, LiveRefusal.dead);
      expect(wrong(await pin('4831')).reason, LiveRefusal.dead);
      // Sesi lama Rina ikut mati; Budi tetap bisa.
      final rinaBearer = '$_tRina.${good.session}';
      expect(((await relay.write(c, rinaBearer, _payload(n: 1), ifMatch: 1)) as LiveRefused).reason, LiveRefusal.dead);
      final env = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect((env.cohosts.single.dead, env.cohosts.single.slot), (true, 1)); // slot tetap terisi

      fake.nextInvites
        ..clear()
        ..add((token: '3ZNB8DK7M2QXPV9HTWRE', pin: '3916'));
      final envAfter = await ok(relay.revoke(c, live.token, 1));
      expect(envAfter.cohosts, isEmpty);
      final fresh = await ok(relay.invite(c, live.token, payload: _payload(n: 2)));
      expect((fresh.invite.slot, fresh.invite.pin), (1, '3916'));
      expect(
        (await relay.checkPin(c, '3ZNB8DK7M2QXPV9HTWRE', pin: '3916', app: _hostApp, active: false)),
        isA<LiveOk>(),
      );
      // Link lama + PIN lama → dicabut (revoked), bukan layar PIN.
      expect(wrong(await pin('4831')).reason, LiveRefusal.revoked);
    });

    test('PIN bukan 4 angka tidak dihitung (400)', () async {
      await start();
      for (final p in ['12', '12345', 'abcd', '']) {
        final r = await relay.checkPin(live.code, _tRina, pin: p, app: _hostApp, active: false);
        expect((r as LiveRefused).reason, LiveRefusal.badRequest, reason: p);
      }
      expect(fake.state(live.code)!.cohosts.first.fails, 0);
    });

    test(
      'AC-CH20 sesi-24j: R7 pukul 19.29 besok 200, 19.31 besok 401 pin; PIN lagi = sesi baru, fails tetap',
      () async {
        now = DateTime.utc(2026, 12, 11, 19, 30);
        await start();
        final bearer = await signIn(_tRina, '4831');
        now = DateTime.utc(2026, 12, 12, 19, 29);
        final w = await ok(relay.write(live.code, bearer, _payload(n: 1), ifMatch: 1));
        expect(w.rev, 2);
        now = DateTime.utc(2026, 12, 12, 19, 31);
        expect(
          ((await relay.write(live.code, bearer, _payload(n: 2), ifMatch: 2)) as LiveRefused).reason,
          LiveRefusal.needPin,
        );
        expect(
          ((await relay.hello(live.code, bearer, app: _hostApp, active: false)) as LiveRefused).reason,
          LiveRefusal.needPin,
        );
        final again = await signIn(_tRina, '4831');
        expect(fake.state(live.code)!.cohosts.first.fails, 0);
        expect((await relay.write(live.code, again, _payload(n: 2), ifMatch: 2)), isA<LiveOk>());
      },
    );

    test('sesi ke-5 membuang sesi tertua', () async {
      await start();
      final first = await signIn(_tRina, '4831');
      for (var i = 0; i < 4; i++) {
        await signIn(_tRina, '4831');
      }
      expect(
        ((await relay.hello(live.code, first, app: _hostApp, active: false)) as LiveRefused).reason,
        LiveRefusal.needPin,
      );
    });

    test('AC-CH21 hello: dilaporkan tanpa layar PIN, dicabut → revoked, 404 → gone', () async {
      await start();
      final bearer = await signIn(_tRina, '4831', app: '3.11.2');
      expect(await relay.hello(live.code, bearer, app: _hostApp, active: true), isA<LiveOk<void>>());
      final e = fake.state(live.code)!.cohosts.first;
      expect((e.app, e.active, e.ready), (_hostApp, true, true));
      await relay.revoke(live.code, live.token, 1);
      expect(
        ((await relay.hello(live.code, bearer, app: _hostApp, active: true)) as LiveRefused).reason,
        LiveRefusal.revoked,
      );
      await relay.delete(live.code, live.token);
      expect(
        ((await relay.hello(live.code, bearer, app: _hostApp, active: true)) as LiveRefused).reason,
        LiveRefusal.gone,
      );
    });
  });

  group('write R6/R7', () {
    test('host: diterima, 412 amplop; co-host: diterima menaikkan rev + by', () async {
      await start();
      final c = live.code;
      final bearer = await signIn(_tRina, '4831');
      final a = await ok(relay.write(c, bearer, _payload(n: 1), ifMatch: 1));
      expect(a.rev, 2);
      final stale = await relay.write(c, live.token, _payload(n: 9), ifMatch: 1);
      final latest = (stale as LiveConflict).latest;
      expect((latest.rev, latest.by, latest.payload), (2, 1, _payload(n: 1)));
      final h = await ok(relay.write(c, live.token, _payload(n: 2), ifMatch: 2));
      expect(h.rev, 3);
      expect(((await relay.fetch(c, meta: 0)) as LiveSnapshot).envelope!.by, 0);
    });

    test('penolakan: revoked, dead, needPin (T tanpa sesi), version, tournament, tooLarge, gone, forbidden', () async {
      await start();
      final c = live.code;
      final bearer = await signIn(_tRina, '4831');
      Future<LiveRefusal> refusal(String b, String payload, {int rev = 1}) async =>
          ((await relay.write(c, b, payload, ifMatch: rev)) as LiveRefused).reason;

      expect(await refusal(_tRina, _payload()), LiveRefusal.needPin); // T saja tidak boleh menulis
      expect(await refusal('$_tRina.$_tBudi', _payload()), LiveRefusal.needPin);
      expect(await refusal(bearer, _payload(app: '3.12.0')), LiveRefusal.version);
      expect(await refusal(bearer, _payload(id: 'lain')), LiveRefusal.tournament);
      expect(await refusal(bearer, 'bukan json'), LiveRefusal.badRequest);
      expect((await relay.write(c, bearer, _payload(app: '3.11.9'), ifMatch: 1)), isA<LiveOk>()); // PATCH beda = ok
      fake.tooLarge = true;
      expect(await refusal(bearer, _payload(), rev: 2), LiveRefusal.tooLarge);
      fake.tooLarge = false;
      expect(await refusal('b' * 64, _payload()), LiveRefusal.forbidden); // host salah
      await relay.revoke(c, live.token, 1);
      expect(await refusal(bearer, _payload(), rev: 2), LiveRefusal.revoked);
    });

    test('SEC-5 R2: R7 Rina langsung berhasil (hostApp/tid dari R2); DO tanpa hostApp → tournament', () async {
      await start();
      final bearer = await signIn(_tRina, '4831');
      expect(await relay.write(live.code, bearer, _payload(n: 1), ifMatch: 1), isA<LiveOk>());

      // Payload R2 tanpa appVersion: hostApp null → semua R7 409 tournament.
      fake.nextInvites.add((token: _tBudi, pin: '7205'));
      final bare = await relay.create(
        jsonEncode({
          'schema': 2,
          'tournament': {'id': 'x'},
        }),
        coHost: true,
      );
      final b =
          (await relay.checkPin(bare.code, _tBudi, pin: '7205', app: _hostApp, active: false)
                  as LiveOk<({String session, int slot})>)
              .value;
      final r = await relay.write(bare.code, '$_tBudi.${b.session}', _payload(id: 'x'), ifMatch: 1);
      expect((r as LiveRefused).reason, LiveRefusal.tournament);
    });

    test('gone: write ke live tak ada → LiveRefused(gone); jawaban tak dikenal dilempar', () async {
      expect(((await relay.write('K7M2QX', _tRina, '{}', ifMatch: 1)) as LiveRefused).reason, LiveRefusal.gone);
      final odd = MockClient((_) async => http.Response('', 500));
      await expectLater(
        LiveRelay(base: Uri.parse('https://relay.test'), client: odd).write('K7M2QX', _tRina, '{}', ifMatch: 1),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 500)),
      );
    });

    test('header: T vs T.S dan If-Match dikutip', () async {
      await start();
      final seen = <http.BaseRequest>[];
      final spy = _Spy(fake.client, seen.add);
      final r = LiveRelay(base: Uri.parse('https://relay.test'), client: spy);
      await r.checkPin(live.code, _tRina, pin: '4831', app: _hostApp, active: false);
      final bearer = await signIn(_tRina, '4831');
      await r.write(live.code, bearer, _payload(n: 1), ifMatch: 1);
      await r.fetch(live.code, since: 1, meta: 0);
      expect(seen[0].headers['Authorization'], 'Bearer $_tRina');
      expect(seen[1].headers['Authorization'], matches(RegExp('^Bearer $_tRina\\.[A-Z2-9]{20}\$')));
      expect(seen[1].headers['If-Match'], '"1"');
      // GET tanpa header apa pun (tanpa preflight, 22.13 #8).
      expect(seen[2].headers.keys.where((k) => k.toLowerCase() != 'content-type'), isEmpty);
      expect(seen[2].url.queryParameters, {'since': '1', 'm': '0'});
    });
  });

  group('cabut dan keluar', () {
    test('AC-CH10/11: revoke satu, revokeAll, slot kosong terkecil dipakai, token lama 403 selamanya', () async {
      await start();
      final c = live.code;
      await ok(relay.invite(c, live.token));
      final budi = await signIn(_tBudi, '7205');
      final env = await ok(relay.revoke(c, live.token, 2));
      expect(env.cohosts.map((e) => e.slot), [1]);
      expect(((await relay.write(c, budi, _payload(n: 1), ifMatch: 1)) as LiveRefused).reason, LiveRefusal.revoked);
      expect((await ok(relay.revoke(c, live.token, 2))).meta, greaterThan(env.meta)); // idempoten
      fake.nextInvites.add((token: '3ZNB8DK7M2QXPV9HTWRE', pin: '1000'));
      expect((await ok(relay.invite(c, live.token))).invite.slot, 2);
      expect(((await relay.write(c, budi, _payload(n: 1), ifMatch: 1)) as LiveRefused).reason, LiveRefusal.revoked);
      expect((await ok(relay.revokeAll(c, live.token))).cohosts, isEmpty);
    });

    test('AC-CH18: token co-host tidak bisa R12, R9, R10, R11, R5, R16', () async {
      await start();
      final c = live.code;
      final bearer = await signIn(_tRina, '4831');
      expect(((await relay.invite(c, bearer)) as LiveRefused).reason, LiveRefusal.forbidden);
      expect(((await relay.revoke(c, bearer, 2)) as LiveRefused).reason, LiveRefusal.forbidden);
      expect(((await relay.revokeAll(c, bearer)) as LiveRefused).reason, LiveRefusal.forbidden);
      expect(((await relay.handOver(c, bearer, 1)) as LiveRefused).reason, LiveRefusal.forbidden);
      await expectLater(
        relay.delete(c, bearer),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 403)),
      );
      await expectLater(
        relay.push(c, bearer, _payload()),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 428)),
      );
    });

    test('AC-CH22 R15: Keluar & mulai baru melepas slot sendiri, rev tetap', () async {
      await start();
      final c = live.code;
      await ok(relay.invite(c, live.token));
      final budi = await signIn(_tBudi, '7205');
      final before = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      final env = await ok(relay.leave(c, budi));
      expect(env.cohosts.map((e) => e.slot), [1]);
      expect(env.rev, before.rev);
      expect(env.meta, greaterThan(before.meta));
      // Sesudah keluar token Budi = dicabut.
      expect(((await relay.leave(c, budi)) as LiveRefused).reason, LiveRefusal.revoked);
    });

    test('takeover R5 (push) mencabut semua co-host; rev naik', () async {
      await start();
      await relay.push(live.code, live.token, _payload(n: 5));
      final env = (await relay.fetch(live.code, meta: 0) as LiveSnapshot).envelope!;
      expect(env.cohosts, isEmpty);
      expect((env.rev, env.by), (2, 0));
    });
  });

  group('serah (R16–R18)', () {
    late String rina;
    late String budi;
    late String newToken;
    late String newHash;

    setUp(() {
      newToken = 'c' * 64;
      newHash = sha256Hex(newToken);
    });

    Future<void> twoReady({bool rinaActive = false}) async {
      await start();
      await ok(relay.invite(live.code, live.token));
      rina = await signIn(_tRina, '4831', active: rinaActive);
      budi = await signIn(_tBudi, '7205');
    }

    test('AC-CH25: minta → klaim → hostKey berganti, token lama 403, slot penerima hilang, rev tetap', () async {
      await twoReady();
      final c = live.code;
      final meta = await ok(relay.handOver(c, live.token, 1));
      var env = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect((env.handover, env.meta), (1, meta));
      final oldKey = env.hostKey;

      final claimed = await ok(relay.claim(c, rina, ifMatch: env.rev, tokenHash: newHash));
      expect(claimed.hostKey, newHash.substring(0, 8));
      expect(claimed.rev, env.rev);
      env = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect((env.hostKey == oldKey, env.handed, env.handover), (false, 1, null));
      expect(env.cohosts.map((e) => e.slot), [2]);
      expect(env.rev, claimed.rev);
      // Host lama: 403 di R6 dan R5; host baru bekerja; Budi tetap menulis dengan sesi lama.
      expect(
        ((await relay.write(c, live.token, _payload(n: 3), ifMatch: env.rev)) as LiveRefused).reason,
        LiveRefusal.forbidden,
      );
      expect(await relay.write(c, newToken, _payload(n: 3), ifMatch: env.rev), isA<LiveOk>());
      expect(await relay.write(c, budi, _payload(n: 4), ifMatch: env.rev + 1), isA<LiveOk>());
    });

    test('R16 menolak: slotGone, dead, notReady, version, active', () async {
      await twoReady();
      final c = live.code;
      Future<LiveRefusal> handOver(int s) async => ((await relay.handOver(c, live.token, s)) as LiveRefused).reason;
      await relay.hello(c, rina, app: _hostApp, active: true);
      expect(await handOver(1), LiveRefusal.active);
      await relay.hello(c, rina, app: '3.12.0', active: false);
      expect(await handOver(1), LiveRefusal.version);
      await ok(relay.revoke(c, live.token, 2));
      expect(await handOver(2), LiveRefusal.slotGone);
      fake.nextInvites.add((token: '3ZNB8DK7M2QXPV9HTWRE', pin: '1000'));
      await ok(relay.invite(c, live.token));
      expect(await handOver(2), LiveRefusal.notReady);
      for (var i = 0; i < 5; i++) {
        await relay.checkPin(c, '3ZNB8DK7M2QXPV9HTWRE', pin: '9999', app: _hostApp, active: false);
      }
      expect(await handOver(2), LiveRefusal.dead);
    });

    test('AC-CH28 kedaluwarsa: klaim setelah 20 detik → expired, host tetap', () async {
      await twoReady();
      final c = live.code;
      await ok(relay.handOver(c, live.token, 1));
      now = now.add(const Duration(seconds: 19));
      final env = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect(env.handover, 1);
      now = now.add(const Duration(seconds: 2));
      final r = await relay.claim(c, rina, ifMatch: env.rev, tokenHash: newHash);
      expect((r as LiveRefused).reason, LiveRefusal.expired);
      final after = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect((after.hostKey, after.handover), (env.hostKey, null)); // amplop tidak lagi menampilkan serah lewat batas
      expect(await relay.write(c, live.token, _payload(n: 1), ifMatch: env.rev), isA<LiveOk>());
    });

    test('AC-CH30: Budi R17 saat handover {1} → expired; rev basi → 412 amplop; token host R17 ditolak', () async {
      await twoReady();
      final c = live.code;
      await ok(relay.handOver(c, live.token, 1));
      expect(((await relay.claim(c, budi, ifMatch: 1, tokenHash: newHash)) as LiveRefused).reason, LiveRefusal.expired);
      final stale = await relay.claim(c, rina, ifMatch: 7, tokenHash: newHash);
      expect((stale as LiveConflict).latest.rev, 1);
      expect(
        ((await relay.claim(c, live.token, ifMatch: 1, tokenHash: newHash)) as LiveRefused).reason,
        LiveRefusal.forbidden,
      );
      expect(((await relay.handOver(c, budi, 1)) as LiveRefused).reason, LiveRefusal.forbidden);
    });

    test('SEC-4: tokenHash janggal / prefiks hostKey → 400 (badRequest), serah tetap tertunda', () async {
      await twoReady();
      final c = live.code;
      await ok(relay.handOver(c, live.token, 1));
      final before = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      final samePrefix = before.hostKey + 'f' * 56;
      for (final h in [newHash.substring(1), newHash.toUpperCase(), '', samePrefix, before.hostKey]) {
        final r = await relay.claim(c, rina, ifMatch: before.rev, tokenHash: h);
        expect((r as LiveRefused).reason, LiveRefusal.badRequest, reason: h);
      }
      final after = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect((after.hostKey, after.handover, after.meta), (before.hostKey, 1, before.meta));
    });

    test('R18 decline: active menandai slot, invalid, lalu serah ditutup; R16 baru mengosongkan declined', () async {
      await twoReady();
      final c = live.code;
      await ok(relay.handOver(c, live.token, 1));
      expect(await relay.decline(c, rina, reason: 'active'), isA<LiveOk<void>>());
      var env = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect((env.handover, env.declined, env.cohosts.first.active), (null, (slot: 1, reason: 'active'), true));
      // Tidak ada serah tertunda lagi → 410.
      expect(((await relay.decline(c, rina, reason: 'invalid')) as LiveRefused).reason, LiveRefusal.expired);
      await ok(relay.handOver(c, live.token, 2));
      env = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect(env.declined, isNull);
      expect(((await relay.decline(c, budi, reason: 'salah')) as LiveRefused).reason, LiveRefusal.badRequest);
      expect(await relay.decline(c, budi, reason: 'invalid'), isA<LiveOk<void>>());
    });

    test('serah ke slot yang lalu dicabut ikut hilang (R10)', () async {
      await twoReady();
      await ok(relay.handOver(live.code, live.token, 1));
      final env = await ok(relay.revoke(live.code, live.token, 1));
      expect(env.handover, isNull);
    });
  });

  group('fetch R3/R4', () {
    test('204 hanya kalau rev dan meta sama; penonton cukup rev', () async {
      await start();
      final c = live.code;
      expect(await relay.fetch(c, since: 1), isA<LiveUnchanged>());
      expect(await relay.fetch(c, since: 1, meta: 1), isA<LiveUnchanged>());
      expect(await relay.fetch(c, since: 1, meta: 0), isA<LiveSnapshot>());
      await ok(relay.invite(c, live.token));
      expect(await relay.fetch(c, since: 1), isA<LiveUnchanged>()); // penonton tidak peduli meta
      expect(await relay.fetch(c, since: 1, meta: 1), isA<LiveSnapshot>());
      expect(await relay.fetch('K7M2QX'), isA<LiveGone>());
    });

    test('gen: DO dibuat ulang dengan kode sama → gen dan hostKey lain', () async {
      await start();
      final c = live.code;
      final env1 = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect(env1.gen, live.gen);
      final newToken = fake.recreate(c, _payload());
      final env2 = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!;
      expect(env2.gen, isNot(env1.gen));
      expect(env2.hostKey, isNot(env1.hostKey));
      expect(newToken, isNot(live.token));
    });
  });

  group('selaras relay nyata (22.3 "Pilihan implementasi CH-1" + "Urutan cek nyata")', () {
    Map<String, String> auth(String bearer, {String? ifMatch}) => {
      'Authorization': 'Bearer $bearer',
      if (ifMatch != null) 'If-Match': ifMatch,
    };
    Uri url(String path, [Map<String, String>? query]) => Uri.https('relay.test', '/live/${live.code}$path', query);
    Future<http.Response> post(String path, Object? body, Map<String, String> headers) =>
        fake.client.post(url(path), headers: headers, body: jsonEncode(body));

    test('R13 hanya T: T.S dan token host → 401 tanpa body; klien melempar LiveRelayException(401)', () async {
      await start();
      final bearer = await signIn(_tRina, '4831');
      final body = {'pin': '4831', 'app': _hostApp, 'active': false};
      for (final b in [bearer, live.token]) {
        final res = await post('/cohosts/pin', body, auth(b));
        expect((res.statusCode, res.body), (401, ''), reason: b);
      }
      await expectLater(
        relay.checkPin(live.code, bearer, pin: '4831', app: _hostApp, active: false),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 401)),
      );
      // pin harus string.
      final res = await post('/cohosts/pin', {'pin': 4831, 'app': _hostApp, 'active': false}, auth(_tRina));
      expect(res.statusCode, 400);
    });

    test('klien membedakan 401: tanpa body = bentuk token, {reason:pin} = needPin, {left} = wrongPin', () async {
      await start();
      final noAuth = await fake.client.put(url(''), headers: {'If-Match': '"1"'}, body: _payload());
      expect((noAuth.statusCode, noAuth.body), (401, ''));
      final bearer = await signIn(_tRina, '4831');
      expect(
        ((await relay.write(live.code, '$_tRina.$_tBudi', _payload(), ifMatch: 1)) as LiveRefused).reason,
        LiveRefusal.needPin,
      );
      final wrong = await relay.checkPin(live.code, _tRina, pin: '0000', app: _hostApp, active: false) as LiveRefused;
      expect((wrong.reason, wrong.left), (LiveRefusal.wrongPin, 4));
      // 401 tanpa body (bug bentuk token) tidak pernah jadi needPin.
      final bare = MockClient((_) async => http.Response('', 401));
      await expectLater(
        LiveRelay(base: Uri.parse('https://relay.test'), client: bare).write(live.code, bearer, '{}', ifMatch: 1),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 401)),
      );
    });

    test('urutan R7: 428 → 400 If-Match → 404 → 403 revoked → 401 pin → 400 JSON → 409 → 412', () async {
      await start();
      final bearer = await signIn(_tRina, '4831');
      Future<http.Response> put(String bearer, {String? ifMatch, String? body, String? code}) => fake.client.put(
        Uri.https('relay.test', '/live/${code ?? live.code}'),
        headers: auth(bearer, ifMatch: ifMatch),
        body: body ?? _payload(n: 1),
      );
      expect((await put(bearer, code: 'K7M2QX')).statusCode, 428); // 428 sebelum 404
      expect((await put(bearer, ifMatch: 'W/"1"')).statusCode, 400);
      expect((await put(bearer, ifMatch: '1')).statusCode, 400);
      expect((await put(bearer, ifMatch: '"${'1' * 16}"')).statusCode, 400);
      expect((await put(bearer, ifMatch: '"1"', code: 'K7M2QX')).statusCode, 404);
      expect((await put('$_tBudi.$_tRina', ifMatch: '"1"')).statusCode, 403); // token aktif dulu
      expect((await put('$_tRina.$_tBudi', ifMatch: '"1"')).statusCode, 401); // sesi
      expect((await put(bearer, ifMatch: '"1"', body: 'x')).statusCode, 400);
      expect((await put(bearer, ifMatch: '"9"')).statusCode, 412);
      expect((await put(bearer, ifMatch: '"1"')).statusCode, 200);
    });

    test('urutan R17: 428 → 400 tokenHash → 400 If-Match → 404 → 400 prefiks → sesi → 410 → 412', () async {
      await twoSigned();
      final bearer = rinaBearer;
      final good = 'd' * 64;
      Future<http.Response> claim(String hash, {String? ifMatch, String? code}) => fake.client.post(
        Uri.https('relay.test', '/live/${code ?? live.code}/handover/claim'),
        headers: auth(bearer, ifMatch: ifMatch),
        body: jsonEncode({'tokenHash': hash}),
      );
      expect((await claim('x')).statusCode, 428); // 428 lebih dulu dari 400 tokenHash
      expect((await claim('x', ifMatch: '"1"')).statusCode, 400);
      expect((await claim(good, ifMatch: 'W/"1"')).statusCode, 400);
      expect((await claim(good, ifMatch: '"1"', code: 'K7M2QX')).statusCode, 404);
      final prefix = fake.state(live.code)!.hostKey + 'a' * 56;
      expect((await claim(prefix, ifMatch: '"1"')).statusCode, 400); // sebelum cek sesi/410
      final noHandover = await claim(good, ifMatch: '"1"');
      expect((noHandover.statusCode, jsonDecode(noHandover.body)['reason']), (410, 'expired'));
      await ok(relay.handOver(live.code, live.token, 1));
      expect((await claim(good, ifMatch: '"7"')).statusCode, 412);
    });

    test('urutan R18: 400 reason sebelum 410; R16 slot 3 → 400 bukan 409 gone; slot dikirim angka JSON', () async {
      await twoSigned();
      final noPending = await post('/handover/decline', {'reason': 'x'}, auth(rinaBearer));
      expect(noPending.statusCode, 400);
      final expired = await post('/handover/decline', {'reason': 'active'}, auth(rinaBearer));
      expect((expired.statusCode, jsonDecode(expired.body)['reason']), (410, 'expired'));
      expect(((await relay.handOver(live.code, live.token, 3)) as LiveRefused).reason, LiveRefusal.badRequest);
      expect(((await relay.handOver(live.code, live.token, 0)) as LiveRefused).reason, LiveRefusal.badRequest);
      final seen = <http.BaseRequest>[];
      await LiveRelay(
        base: Uri.parse('https://relay.test'),
        client: _Spy(fake.client, seen.add),
      ).handOver(live.code, live.token, 1);
      expect(jsonDecode((seen.single as http.Request).body), {'slot': 1});
    });

    test('dua klaim paralel (hash beda): satu 200, satu 403 revoked', () async {
      await twoSigned();
      await ok(relay.handOver(live.code, live.token, 1));
      final results = await Future.wait([
        relay.claim(live.code, rinaBearer, ifMatch: 1, tokenHash: 'e' * 64),
        relay.claim(live.code, rinaBearer, ifMatch: 1, tokenHash: 'f' * 64),
      ]);
      expect(results.whereType<LiveOk>(), hasLength(1));
      expect(results.whereType<LiveRefused>().single.reason, LiveRefusal.revoked);
    });

    test('klien menormalkan T dan S ke huruf besar; token host apa adanya', () async {
      await start();
      final seen = <http.BaseRequest>[];
      final r = LiveRelay(base: Uri.parse('https://relay.test'), client: _Spy(fake.client, seen.add));
      final ok1 = await ok(r.checkPin(live.code, _tRina.toLowerCase(), pin: '4831', app: _hostApp, active: false));
      expect(seen.last.headers['Authorization'], 'Bearer $_tRina');
      final lower = '${_tRina.toLowerCase()}.${ok1.session.toLowerCase()}';
      expect(await r.write(live.code, lower, _payload(n: 1), ifMatch: 1), isA<LiveOk>());
      expect(seen.last.headers['Authorization'], 'Bearer $_tRina.${ok1.session}');
      await r.write(live.code, live.token, _payload(n: 2), ifMatch: 2);
      expect(seen.last.headers['Authorization'], 'Bearer ${live.token}');
    });

    test('R1 appVersion host tak sah: hostApp null, R7 409 tournament (bukan 400 untuk host)', () async {
      await start(coHost: false);
      await ok(
        relay.invite(
          live.code,
          live.token,
          payload: jsonEncode({
            'schema': 2,
            'appVersion': 'x',
            'tournament': {'id': 't-garuda'},
          }),
        ),
      );
      final bearer = await signIn(_tRina, '4831');
      expect(fake.state(live.code)!.hostApp, isNull);
      expect(
        ((await relay.write(live.code, bearer, _payload(n: 1), ifMatch: 2)) as LiveRefused).reason,
        LiveRefusal.tournament,
      );
    });

    test(
      'rev dan meta: R9 pertama rev+1, berikutnya tetap; R10 selalu meta+1; R14 tanpa perubahan tetap; R5; R17 rev tetap',
      () async {
        await start(coHost: false);
        final c = live.code;
        final first = await ok(relay.invite(c, live.token, payload: _payload(n: 1)));
        final second = await ok(relay.invite(c, live.token));
        expect((first.rev, second.rev, second.meta - first.meta), (2, 2, 1));
        final rina = await signIn(_tRina, '4831');
        final m0 = fake.state(c)!.meta;
        await relay.hello(c, rina, app: _hostApp, active: false); // sama dengan laporan PIN
        expect(fake.state(c)!.meta, m0);
        await relay.hello(c, rina, app: _hostApp, active: true);
        expect(fake.state(c)!.meta, m0 + 1);
        final e = await ok(relay.revoke(c, live.token, 2));
        final e2 = await ok(relay.revoke(c, live.token, 2));
        expect(e2.meta, e.meta + 1);
        await ok(relay.revokeAll(c, live.token));
        final before = fake.state(c)!.meta;
        await relay.push(c, live.token, _payload(n: 3)); // R5 tanpa co-host: meta tetap
        expect(fake.state(c)!.meta, before);
      },
    );

    test('R5 meta+1 hanya kalau ada co-host; R17 tidak menaikkan rev', () async {
      await twoSigned();
      final c = live.code;
      await ok(relay.handOver(c, live.token, 1));
      final rev = (await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!.rev;
      final newHost = 'a1' * 32;
      final claimed = await ok(relay.claim(c, rinaBearer, ifMatch: rev, tokenHash: sha256Hex(newHost)));
      expect(claimed.rev, rev);
      expect((await relay.fetch(c, meta: 0) as LiveSnapshot).envelope!.rev, rev);
      final m = fake.state(c)!.meta;
      await relay.push(c, newHost, _payload(n: 4)); // Budi masih ada → meta + 1
      expect(fake.state(c)!.meta, m + 1);
    });

    test('Cache-Control: no-store di semua jawaban, juga 204/4xx', () async {
      await start();
      final rina = await signIn(_tRina, '4831');
      final responses = [
        await fake.client.get(url('', {'since': '1'})), // 204
        await fake.client.get(url('')), // 200
        await fake.client.get(Uri.https('relay.test', '/live/K7M2QX')), // 404
        await fake.client.put(
          url(''),
          headers: auth(rina, ifMatch: '"9"'),
          body: _payload(),
        ), // 412
        await fake.client.put(url('')), // 401
        await fake.client.put(url(''), headers: auth(rina)), // 428
        await post('/cohosts/hello', {'app': _hostApp, 'active': false}, auth(rina)), // 204
      ];
      expect(responses.map((r) => r.statusCode), [204, 200, 404, 412, 401, 428, 204]);
      for (final r in responses) {
        expect(r.headers['cache-control'], 'no-store', reason: '${r.statusCode}');
      }
    });
  });

  group('jawaban relay bentuk salah → 502 (satu helper decode)', () {
    final tok = 'a' * 64;
    Future<Object?> call(int status, Object body, Future<Object?> Function(LiveRelay r) f) {
      final client = MockClient((_) async => http.Response(jsonEncode(body), status));
      return f(LiveRelay(base: Uri.parse('https://relay.test'), client: client)).then<Object?>((v) => v);
    }

    Matcher is502() => throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 502));
    final good = {'code': 'K7M2QX', 'token': 'a' * 64, 'gen': 'a1b2c3d4e5f60718'};

    test('create R1/R2', () async {
      for (final bad in [
        {...good, 'code': 'k7m2qx'},
        {...good, 'token': 'A' * 64},
        {...good, 'token': 5},
        {...good, 'gen': 'xyz'},
        {
          ...good,
          'cohost': {'slot': 3, 'token': _tRina, 'pin': '4831'},
        },
        {
          ...good,
          'cohost': {'slot': 1, 'token': _tRina.toLowerCase(), 'pin': '4831'},
        },
        {
          ...good,
          'cohost': {'slot': 1, 'token': _tRina, 'pin': '48311'},
        },
        {
          ...good,
          'cohost': {'slot': 1, 'token': _tRina, 'pin': 4831},
        },
        {...good, 'cohost': 'x', 'rev': 1},
        {...good, 'rev': 'x'},
      ]) {
        await expectLater(call(201, bad, (r) => r.create('{}', coHost: true)), is502(), reason: '$bad');
      }
      await expectLater(call(201, [], (r) => r.create('{}')), is502());
    });

    test('write, fetch, invite, checkPin, handOver, claim', () async {
      await expectLater(call(200, {'rev': 'x', 'at': 1}, (r) => r.write('K7M2QX', tok, '{}', ifMatch: 1)), is502());
      await expectLater(call(200, {'rev': 2}, (r) => r.write('K7M2QX', tok, '{}', ifMatch: 1)), is502());
      await expectLater(call(200, {'rev': 1, 'payload': 5}, (r) => r.fetch('K7M2QX')), is502());
      await expectLater(call(200, {'payload': 'x'}, (r) => r.fetch('K7M2QX')), is502());
      final inv = {'slot': 1, 'token': _tRina, 'pin': '4831', 'rev': 2, 'meta': 1, 'gen': null};
      for (final bad in [
        {...inv, 'slot': 0},
        {...inv, 'pin': '12a4'},
        {...inv, 'rev': 0},
        {...inv, 'meta': -1},
        {...inv, 'gen': 'ZZ'},
      ]) {
        await expectLater(call(201, bad, (r) => r.invite('K7M2QX', tok)), is502(), reason: '$bad');
      }
      for (final bad in [
        {'session': _tRina.substring(1), 'slot': 1},
        {'session': 'a' * 20, 'slot': 1},
        {'session': _tRina, 'slot': 5},
        {'session': _tRina},
      ]) {
        await expectLater(
          call(200, bad, (r) => r.checkPin('K7M2QX', _tRina, pin: '4831', app: _hostApp, active: false)),
          is502(),
          reason: '$bad',
        );
      }
      await expectLater(call(202, {'meta': 'x'}, (r) => r.handOver('K7M2QX', tok, 1)), is502());
      for (final bad in [
        {'rev': 1, 'meta': 1, 'hostKey': 'abc'},
        {'rev': 1, 'meta': 1, 'hostKey': 'ABCDEF01'},
        {'rev': 1, 'meta': 1},
        {'rev': 1.5, 'meta': 1, 'hostKey': 'abcdef01'},
      ]) {
        await expectLater(
          call(200, bad, (r) => r.claim('K7M2QX', _tRina, ifMatch: 1, tokenHash: tok)),
          is502(),
          reason: '$bad',
        );
      }
      // Body bukan JSON.
      final junk = MockClient((_) async => http.Response('<html>', 200));
      await expectLater(
        LiveRelay(base: Uri.parse('https://relay.test'), client: junk).write('K7M2QX', tok, '{}', ifMatch: 1),
        is502(),
      );
      // reason / left bukan tipe yang benar tidak melempar TypeError.
      await expectLater(
        call(409, {'reason': 5}, (r) => r.write('K7M2QX', tok, '{}', ifMatch: 1)),
        throwsA(isA<LiveRelayException>()),
      );
      expect(
        await call(
          401,
          {'left': 'x'},
          (r) => r.hello('K7M2QX', _tRina, app: _hostApp, active: false),
        ).then((_) => 0).onError<LiveRelayException>((e, _) => e.status),
        401,
      );
    });

    test('fetchShared: ketat, amplop non-null; 204 dan 404 dibedakan', () async {
      await start();
      final c = live.code;
      final s1 = await relay.fetchShared(c, since: 0, meta: 0);
      expect((s1.envelope!.rev, s1.gone), (1, false));
      final s2 = await relay.fetchShared(c, since: 1, meta: 1);
      expect((s2.envelope, s2.gone), (null, false));
      final s3 = await relay.fetchShared('K7M2QX', since: 1, meta: 1);
      expect(s3.gone, true);
      await expectLater(call(200, {..._envelope(), 'by': 9}, (r) => r.fetchShared(c, since: 0, meta: 0)), is502());
    });
  });

  group('simpanan dan token host', () {
    test('ClaimUndo kosong {} round trip', () async {
      final box = _MapBox({});
      final store = TournamentStore(box);
      await store.saveClaimUndo(const ClaimUndo());
      expect(box.data['claimUndo'], '{}');
      final back = store.loadClaimUndo()!;
      expect((back.active, back.lastFinished, back.live), (null, null, null));
    });

    test('token host hasil klaim (Random.secure 32 byte hex) = 64 hex dan sah sebagai claim', () {
      final rnd = Random.secure();
      final token = [for (var i = 0; i < 32; i++) rnd.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
      expect(token, matches(RegExp(r'^[0-9a-f]{64}$')));
      final json = jsonEncode({'tournamentId': 't', 'code': 'K7M2QX', 'token': token, 'claim': true});
      expect(LiveSession.fromJson(json)!.claim, isTrue);
      expect(sha256Hex(token), matches(RegExp(r'^[0-9a-f]{64}$')));
    });
  });

  group('FakeRelay meniru parsePayload dan credential relay', () {
    test('host bentuk selain 64 hex = 401; payload tanpa schema/tournament = 400', () async {
      await start(coHost: false);
      await expectLater(
        relay.push(live.code, 'rahasia', _payload()),
        throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 401)),
      );
      for (final bad in ['{}', '{"schema":"2","tournament":{}}', '{"schema":2,"tournament":5}', '[]', 'x']) {
        await expectLater(
          relay.push(live.code, live.token, bad),
          throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 400)),
          reason: bad,
        );
        await expectLater(
          relay.create(bad),
          throwsA(isA<LiveRelayException>().having((e) => e.status, 'status', 400)),
          reason: bad,
        );
      }
    });
  });
}

class _Spy extends http.BaseClient {
  final http.Client inner;
  final void Function(http.BaseRequest) onSend;
  _Spy(this.inner, this.onSend);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    onSend(request);
    return inner.send(request);
  }
}

/// Box Hive minimal di atas Map; `failWrites` meniru disk penuh.
class _MapBox implements Box<String> {
  final Map<String, String> data;
  final bool failWrites;
  _MapBox(this.data, {this.failWrites = false});

  @override
  String? get(dynamic key, {String? defaultValue}) => data[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, String value) async {
    if (failWrites) throw Exception('disk penuh');
    data[key as String] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    if (failWrites) throw Exception('disk penuh');
    data.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
