import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:match_addict/core/app_version.dart';
import 'package:match_addict/features/live/live_host_controller.dart';
import 'package:match_addict/features/live/shared_sync.dart';
import 'package:match_addict/features/schedule/tournament_controller.dart';
import 'package:match_addict/models/models.dart';
import 'package:match_addict/services/live/live_relay.dart';
import 'package:match_addict/services/storage/tournament_codec.dart';
import 'package:match_addict/services/storage/tournament_store.dart';

import 'fake_relay.dart';

/// Fixture bersama Co-host (logic.md 22.12, PRD 19.7), pemilik untuk CH-5/6/7/13: "Mabar Jumat PB Garuda", Padel,
/// Mixed, 16 pemain (urutan frame 24f), Court 1–4, Americano 21, booking 19.00–22.00, live `K7M2QX`; Rina = Co-host 1
/// (`4HTW…`, PIN 4831), Budi = Co-host 2 (`9KQP…`, PIN 7205). Tiap HP satu `ProviderContainer` di atas satu
/// [FakeRelay], masing-masing dengan jaringan sendiri ([Net]).

const garudaName = 'Mabar Jumat PB Garuda';
const garudaCode = 'K7M2QX';
const rinaToken = '4HTW9R2M5K7Q3X8P6N4C';
const rinaPin = '4831';
const budiToken = '9KQPA2B3C4D5E6F7G8H9';
const budiPin = '7205';

/// PIN undangan berikutnya di fixture (19K, 19O).
const nextPins = ['3916', '6047'];

const garudaPlayers = [
  'Andi',
  'Budi',
  'Citra',
  'Dewi',
  'Eko',
  'Fajar',
  'Gita',
  'Hadi',
  'Indra',
  'Joko',
  'Kiki',
  'Lina',
  'Maya',
  'Nanda',
  'Oki',
  'Sari',
];

/// Jumat 19.00: turnamen dibuat, live menyala.
final garudaStart = DateTime(2026, 12, 11, 19);

TournamentConfig garudaConfig() => TournamentConfig(
  sport: SportType.padel,
  mode: PartnerMode.mixed,
  matchDurationMinutes: 15,
  format: const ScoreFormat(ScoringMethod.americano, 21),
  name: garudaName,
  courts: [
    for (var i = 1; i <= 4; i++) Court(id: 'c$i', name: 'Court $i', colorIndex: i - 1, bookingDurationMinutes: 180),
  ],
  players: [for (var i = 0; i < garudaPlayers.length; i++) Player(id: 'p$i', name: garudaPlayers[i])],
);

enum NetMode {
  online,

  /// Tanpa sinyal: tiap permintaan langsung gagal.
  offline,

  /// Sinyal hilang: tidak ada jawaban sama sekali (batas tunggu 10 detik yang memutus).
  stall,

  /// `PUT` sampai di relay, balasannya hilang (22.12 "timeout-landed").
  dropPutResponse,
}

/// Jaringan satu HP di atas relay bersama.
class Net {
  final FakeRelay fake;
  NetMode mode = NetMode.online;
  Net(this.fake);

  late final http.Client client = MockClient((req) async {
    switch (mode) {
      case NetMode.offline:
        throw http.ClientException('tidak ada internet');
      case NetMode.stall:
        return Completer<http.Response>().future;
      case NetMode.online || NetMode.dropPutResponse:
        final copy = http.Request(req.method, req.url)
          ..headers.addAll(req.headers)
          ..bodyBytes = req.bodyBytes;
        final res = await http.Response.fromStream(await fake.client.send(copy));
        if (mode == NetMode.dropPutResponse && req.method == 'PUT') return Completer<http.Response>().future;
        return res;
    }
  });

  LiveRelay get relay => LiveRelay(base: Uri.parse('https://relay.test'), client: client);
}

/// Satu HP: container + jaringan + simpanannya.
class Phone {
  final ProviderContainer c;
  final Net net;
  final TournamentStore store;
  Phone(this.c, this.net, this.store);

  ActiveTournament? get active => c.read(tournamentProvider);
  TournamentController get ctl => c.read(tournamentProvider.notifier);
  SharedSyncController get sync => c.read(sharedSyncProvider.notifier);
  SharedSyncView? get view => c.read(sharedSyncViewProvider);
  LiveSession? get session => c.read(liveSessionProvider);

  /// Match di round [round] (bawaan: terakhir) di court bernama [court].
  MatchGame match(String court, {int? round}) {
    final a = active!;
    final r = round ?? a.roundCount;
    return a.matchesOfRound(r).firstWhere((m) => a.courtById(m.courtId).name == court);
  }
}

class CoHostWorld {
  DateTime now = garudaStart;
  late final FakeRelay fake = FakeRelay(clock: () => now);

  /// Relay tanpa HP (persiapan fixture: undang, PIN).
  late final LiveRelay setup = LiveRelay(base: Uri.parse('https://relay.test'), client: fake.client);

  late Phone host;
  Phone? rina;
  Phone? budi;
  final _all = <Phone>[];

  /// HP host dibuat (atau dibuat ulang di atas [store] yang sama = app dibuka lagi, AC-CH15).
  Phone openHost({TournamentStore? store, NetMode net = NetMode.online, List<Override> overrides = const []}) {
    final phone = _phone(store ?? TournamentStore.memory(), net: net, overrides: overrides);
    // Seperti MabarApp: live host (dan sync lewat dia) hidup sepanjang app.
    phone.c.listen(liveHostProvider, (_, __) {});
    return host = phone;
  }

  Phone _phone(
    TournamentStore store, {
    NetMode net = NetMode.online,
    String? version,
    List<Override> overrides = const [],
  }) {
    final n = Net(fake)..mode = net;
    final c = ProviderContainer(
      overrides: [
        tournamentStoreProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(() => now),
        liveRelayProvider.overrideWithValue(n.relay),
        if (version != null) appVersionProvider.overrideWithValue(version),
        ...overrides,
      ],
    );
    final p = Phone(c, n, store);
    _all.add(p);
    return p;
  }

  /// 19.30, R3 berjalan: R1 dan R2 lengkap (tiap court 12–9), live menyala (`K7M2QX`). Mode sendiri.
  Future<void> startGaruda({List<Override> hostOverrides = const []}) async {
    openHost(overrides: hostOverrides);
    host.ctl.startIfNeeded(garudaConfig());
    for (var r = 0; r < 2; r++) {
      now = now.add(const Duration(minutes: 15));
      for (final m in host.active!.matchesOfRound(host.active!.roundCount)) {
        host.ctl.submitScore(m.id, const [SetScore(side1: 12, side2: 9)]);
      }
      host.ctl.generateNextRound();
    }
    fake.nextCodes.add(garudaCode);
    final started = await host.c.read(liveHostProvider.notifier).start();
    expect(started, LiveStartResult.started);
  }

  /// Host mengundang Co-host [slot] (R9 + `LiveSession.coHosts`; alur layar = CH-6).
  Future<void> invite(String token, String pin) async {
    fake.nextInvites.add((token: token, pin: pin));
    final s = host.session!;
    final r = await setup.invite(
      s.code,
      s.token,
      payload: s.coHosts.isEmpty ? TournamentCodec.encode(host.active!) : null,
    );
    final inv = (r as LiveOk<LiveInvite>).value;
    host.c
        .read(liveSessionProvider.notifier)
        .set(
          host.session!.copyWith(
            coHosts: [
              ...host.session!.coHosts,
              CoHostRef(slot: inv.invite.slot, id: inv.invite.token.substring(0, 4)),
            ],
            gen: host.session!.gen ?? inv.gen,
          ),
        );
  }

  /// HP co-host masuk: PIN benar (R13) → sesi tab → mode co-host (alur layar = CH-7).
  Future<Phone> join(String token, String pin, {String? version, List<Override> overrides = const []}) async {
    final r = await setup.checkPin(garudaCode, token, pin: pin, app: version ?? appVersion, active: false);
    final session = (r as LiveOk<({String session, int slot})>).value.session;
    final p = _phone(TournamentStore.memory(), version: version, overrides: overrides);
    p.c.listen(sharedSyncProvider, (_, __) {});
    p.sync.startCoHost(CoHostCredential(code: garudaCode, token: token, session: session));
    return p;
  }

  /// 19A: live + Rina (dan Budi kalau [withBudi]) sudah masuk; semua HP sudah mengambil sekali.
  Future<void> startShared(
    WidgetTester tester, {
    bool withBudi = true,
    String? rinaVersion,
    String? budiVersion,
    List<Override> hostOverrides = const [],
    List<Override> rinaOverrides = const [],
  }) async {
    await startGaruda(hostOverrides: hostOverrides);
    await invite(rinaToken, rinaPin);
    if (withBudi) await invite(budiToken, budiPin);
    rina = await join(rinaToken, rinaPin, version: rinaVersion, overrides: rinaOverrides);
    if (withBudi) budi = await join(budiToken, budiPin, version: budiVersion);
    await settle(tester);
  }

  int get rev => fake.lives[garudaCode]!.rev;
  String get relayPayload => fake.lives[garudaCode]!.payload;

  /// Microtask + balasan relay tiruan selesai; [d] = jam palsu maju (timer ambil 10 detik, batas tunggu).
  Future<void> settle(WidgetTester tester, [Duration d = Duration.zero]) async {
    await tester.pump(d);
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
  }

  /// Satu siklus ambil (10 detik) untuk semua HP.
  Future<void> cycle(WidgetTester tester) => settle(tester, SharedSyncController.interval);

  /// Wajib di akhir test: timer ambil dibatalkan sebelum pemeriksaan timer `testWidgets`.
  void dispose() {
    for (final p in _all) {
      p.c.dispose();
    }
    _all.clear();
  }

  void drop(Phone p) {
    p.c.dispose();
    _all.remove(p);
  }
}
