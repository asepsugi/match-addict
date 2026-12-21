import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture, immutable, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/models.dart';
import '../../services/live/co_host.dart';
import '../../services/pairing/player_name_parser.dart';
import '../../services/ranking/group_knockout_ranking.dart';
import '../../services/ranking/ranking_calculator.dart';
import '../../services/schedule/endless_round_generator.dart';
import '../../services/schedule/group_stage.dart';
import '../../services/schedule/knockout_bracket.dart';
import '../../services/schedule/player_swap.dart';
import '../../services/schedule/playoff_format.dart';
import '../../services/schedule/round_robin_generator.dart';
import '../../services/schedule/sparing_fixed_generator.dart';
import '../../services/scoring/score_reset.dart';
import '../../services/storage/last_settings.dart';
import '../../services/storage/tournament_codec.dart';
import '../../services/storage/tournament_limits.dart';
import '../../services/storage/tournament_store.dart';
import '../live/co_host_mode.dart';
import '../live/shared_sync.dart';

/// Penyimpanan turnamen di device. Di-override di `main()` dengan box Hive yang
/// sudah dibuka; default-nya memori saja supaya test tidak perlu plugin.
final tournamentStoreProvider = Provider<TournamentStore>((ref) => TournamentStore.memory());

/// Jam sekarang. Di-override test supaya teks yang bergantung jam ("45m dari 2 jam") sama dengan frame.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Sumber kebenaran tunggal untuk turnamen yang sedang jalan.
class TournamentController extends Notifier<ActiveTournament?> {
  TournamentStore get _store => ref.read(tournamentStoreProvider);

  /// Gerbang tulis klaim serah tertunda (`docs/data.md` → Klaim tertunda): satu tempat, semua mutator no-op.
  bool get _readOnly => ref.read(claimPendingProvider);

  /// Config yang dipakai memulai turnamen di sesi ini (lihat [startIfNeeded]).
  TournamentConfig? _startedFrom;

  /// Id turnamen pemilik tiap config yang pernah dipasang di state (termasuk hasil resume). Layar yang masih memegang
  /// config lama turnamen yang sama (ubah format/juara 3, Buat bagan 3 grup mengganti `state.config`) tidak boleh
  /// meregenerate jadwal, juga setelah resume saat [_startedFrom] null (logic.md 21.12 #6).
  final _configOwner = Expando<String>('configOwner');

  @override
  ActiveTournament? build() {
    // Auto-save lewat satu listener: semua mutasi di controller ini berakhir di
    // `state =`, jadi tidak ada call site yang bisa lupa menyimpan.
    listenSelf((_, next) {
      if (next == null) return;
      _configOwner[next.config] = next.tournament.id;
      // Di rilis store melewati bentuk yang tak terbaca; di test bug mutatornya harus langsung gagal di sini.
      assert(TournamentCodec.canEncode(next), 'Mutator menghasilkan turnamen yang tidak bisa disimpan (docs/data.md).');
      unawaited(_store.saveActive(next));
    });
    // Resume: kalau app sebelumnya di-kill, turnamennya kembali dari sini.
    final loaded = _store.loadActive();
    if (loaded != null) _configOwner[loaded.config] = loaded.tournament.id;
    return loaded;
  }

  /// Mulai turnamen baru dari [config]. Tidak melakukan apa-apa kalau turnamen
  /// dengan config yang sama sudah jalan (mis. screen di-rebuild).
  void startIfNeeded(TournamentConfig config) {
    if (_readOnly) return;
    // Dua-duanya perlu: config di state berganti kalau host menambah pemain,
    // sementara layar Konfigurasi di belakangnya masih memegang config awal.
    if (state != null &&
        (identical(state!.config, config) ||
            identical(_startedFrom, config) ||
            _configOwner[config] == state!.tournament.id)) {
      return;
    }
    _startedFrom = config;

    // Fixed sparing (logic.md §13.2): generator diagonal per klub, daftar per klub urut `config.fixedPairs` karena urutan
    // itu indeks generator (G1…, M1…). Istirahatnya bisa beberapa pasangan per round → `restingPairIdsByRound`.
    final clubs = config.clubs;
    final sparing = clubs != null && config.mode == PartnerMode.fixed
        ? SparingFixedGenerator.generate(
            club1: config.pairsOfClub(clubs[0].id),
            club2: config.pairsOfClub(clubs[1].id),
            courts: config.courts,
          )
        : null;
    // Grup + Gugur (logic.md §18.10): round-robin per grup, urutan `groups` (bukan `fixedPairs`), tanpa bye (GU5).
    final groupStage = config.groupKnockout != null && config.mode == PartnerMode.fixed
        ? GroupStage.schedule(
            groups: [
              for (final ids in config.groupKnockout!.groups)
                [
                  for (final id in ids)
                    if (config.fixedPairs?.where((p) => p.id == id).firstOrNull case final pair?) pair,
                ],
            ],
            courts: config.courts,
          )
        : null;
    final schedule = sparing != null || groupStage != null
        ? null
        : config.mode == PartnerMode.fixed
        ? RoundRobinGenerator.generate(pairs: config.fixedPairs ?? const [], courts: config.courts)
        : const FixedSchedule(matches: [], byePairIdByRound: {});

    state = ActiveTournament(
      tournament: Tournament(
        id: const Uuid().v4(),
        createdAt: ref.read(clockProvider)(),
        config: config,
        matches: groupStage ?? sparing?.matches ?? schedule!.matches,
      ),
      byePairIdByRound: schedule?.byePairIdByRound ?? const {},
      restingPairIdsByRound: sparing?.restingPairIdsByRound ?? const {},
    );

    // Pengaturan terakhir per olahraga: ditulis saat turnamen dimulai, bukan saat Konfigurasi ditinggalkan.
    unawaited(_store.saveLastSettings(config.sport, LastSettings.fromConfig(config)));

    // Mixed dan Mexicano tidak punya jadwal di awal — round 1 langsung digenerate. Sengaja `state =` langsung, bukan
    // `_commit` (22.4): turnamen baru tidak boleh terkirim sebagai tulisan bersama ke live turnamen lain.
    if (config.mode.isEndless) {
      final withRound = _withNextRound(state!);
      if (withRound != null) state = withRound.next;
    }
  }

  /// Mixed dan Mexicano: buat round berikutnya dari history yang sudah ada.
  Future<CommitResult> generateNextRound() {
    final current = state;
    final withRound = current == null ? null : _withNextRound(current);
    if (withRound == null) return _invalid();
    return _commit(withRound.next, CommitAction.nextRound(withRound.round));
  }

  /// Round berikutnya dari [current]; null = belum boleh / tidak bisa dibuat. Dipakai [startIfNeeded] (round 1, tanpa
  /// `_commit`) dan [generateNextRound].
  ({ActiveTournament next, int round})? _withNextRound(ActiveTournament current) {
    final now = ref.read(clockProvider)();
    // Grup + Gugur: jadwal sudah lengkap sejak awal, round tambahan tanpa `phase` ditolak codec (GR10).
    if (current.config.isGroupKnockout || !current.canGenerateNextRound(now)) return null;

    final roundNumber = current.roundCount + 1;
    // Pemain telat tidak ada di Mexicano (keputusan 28), jadi generatornya memang tidak menerima latePlayerIds.
    assert(current.config.mode != PartnerMode.mexicano || current.latePlayerIds.isEmpty);
    // Mexicano: pasangan dari Klasemen Point %, bukan `rankingMethodProvider` (AC-M10); tanpa pemain telat.
    final round = current.config.mode == PartnerMode.mexicano
        ? EndlessRoundGenerator.generateMexicanoRound(
            players: current.activePlayers,
            courts: current.courtsAvailableAt(now),
            history: current.matches,
            roundNumber: roundNumber,
            seed: current.drawSeed,
            format: current.config.format,
          )
        : current.config.isSparing
        ? EndlessRoundGenerator.generateSparingRound(
            club1: current.activePlayersByClub.$1,
            club2: current.activePlayersByClub.$2,
            courts: current.courtsAvailableAt(now),
            history: current.matches,
            roundNumber: roundNumber,
            seed: current.drawSeed,
            latePlayerIds: current.latePlayerIds,
          )
        : EndlessRoundGenerator.generateRound(
            players: current.activePlayers,
            courts: current.courtsAvailableAt(now),
            history: current.matches,
            roundNumber: roundNumber,
            seed: current.drawSeed,
            latePlayerIds: current.latePlayerIds,
          );
    if (round == null) return null;

    return (
      next: current.copyWith(
        tournament: current.tournament.copyWith(matches: [...current.matches, ...round.matches]),
        resting: {...current.restingPlayerIdsByRound, roundNumber: round.resting.map((p) => p.id).toList()},
      ),
      round: roundNumber,
    );
  }

  /// Mode Mixed: hapus round terakhir yang belum ada skornya. Host lalu
  /// menekan "Buat R…" lagi dengan peserta terbaru (mis. pemain baru datang).
  Future<CommitResult> cancelLastRound() {
    final current = state;
    if (current == null || !current.canCancelLastRound) return _invalid();

    final round = current.roundCount;
    return _commit(
      current.copyWith(
        tournament: current.tournament.copyWith(
          matches: [
            for (final m in current.matches)
              if (m.roundNumber != round) m,
          ],
        ),
        resting: {...current.restingPlayerIdsByRound}..remove(round),
      ),
      const CommitAction.other(),
    );
  }

  /// Mode Mixed: tambah pemain di tengah turnamen, ikut mulai round berikutnya.
  /// `error` = pesan untuk ditampilkan (non-null ⇒ `result` = `invalid`); `result` = jawaban commit (22.4).
  /// Sparing: [clubId] wajib salah satu klub turnamen (AC-S12) — pemain tanpa klub membuat simpanan ditolak saat
  /// dibaca; nama dicek terhadap kedua klub. Di turnamen biasa [clubId] diabaikan.
  Future<({String? error, CommitResult result})> addPlayer(String rawName, {String? clubId}) {
    final current = state;
    if (current == null || current.config.mode != PartnerMode.mixed) return _rejected(null);
    final sparing = current.config.isSparing;
    // Layar mematikan Tambah sampai klub dipilih; return tetap ada sebagai pengaman di rilis.
    final validClub = !sparing || current.config.clubById(clubId) != null;
    assert(validClub, 'Pemain baru turnamen sparing wajib salah satu klub turnamen (AC-S12, S1).');
    if (!validClub) return _rejected('Pilih klub');

    // Tombol Tambah mati di batas ini (A-7); penjaga ini hanya pengaman, tanpa teks baru.
    if (current.config.players.length >= TournamentLimits.maxPlayersToAdd) return _rejected(null);
    final name = PlayerNameParser.parse(rawName).names.firstOrNull;
    if (name == null) return _rejected('Nama tidak boleh kosong');
    final taken = current.config.players.where((p) => p.name.toLowerCase() == name.toLowerCase());
    if (taken.isNotEmpty) {
      // Nama yang tertulis di daftar, bukan ketikan host ("andi p" → "Andi P sudah ada").
      final existing = taken.first;
      // Sparing menyebut klubnya ("Andi sudah ada di PB Garuda", 15l); turnamen biasa tanpa klub.
      final where = current.config.clubOfPlayer(existing.id)?.name ?? 'daftar';
      return _rejected(
        current.withdrawnPlayerIds.contains(existing.id)
            ? '${existing.name} sudah ada — pakai "Kembalikan" di bawah'
            : '${existing.name} sudah ada di $where',
      );
    }
    const limit = TournamentConfig.maxPlayers;
    if (current.activePlayers.length >= limit) return _rejected('Maksimal $limit pemain aktif');

    final player = Player(id: const Uuid().v4(), name: name, clubId: sparing ? clubId : null);
    return _committed(
      _commit(
        current.copyWith(
          tournament: current.tournament.copyWith(
            config: current.config.copyWith(players: [...current.config.players, player]),
          ),
        ),
        const CommitAction.other(),
      ),
    );
  }

  /// Mode Mixed: pemain keluar (cedera, pulang duluan). Berlaku mulai round
  /// berikutnya — match yang sudah terjadwal tetap ada, host bisa menandainya WO.
  /// `invalid` kalau sisa pemain aktif tidak cukup untuk satu match (sparing: klubnya tinggal 2 aktif,
  /// [ActiveTournament.canWithdraw]).
  Future<CommitResult> withdrawPlayer(String playerId) {
    final current = state;
    // Grup + Gugur: pemain pulang = WO (PRD 16.9); `withdrawn` harus kosong (GR17).
    if (current == null || current.config.isGroupKnockout || !current.canWithdraw(playerId)) return _invalid();
    return _commit(current.copyWith(withdrawn: {...current.withdrawnPlayerIds, playerId}), const CommitAction.other());
  }

  /// Kebalikan [withdrawPlayer]; kalau tertinggal, dia menyusul seperti pemain baru
  /// (`EndlessRoundGenerator.priorityOrder`). Sparing: kembali ke klubnya sendiri, karena `clubId` tidak pernah
  /// berubah (K8) — tidak ada yang perlu diubah di sini.
  Future<({String? error, CommitResult result})> reinstatePlayer(String playerId) {
    final current = state;
    // Mexicano: hanya pemain yang tidak absen di round mana pun ([ActiveTournament.canReinstate]); state tidak berubah.
    if (current == null || !current.canReinstate(playerId)) return _rejected(null);
    // Sparing: dia kembali ke klubnya sendiri; tanpa klub yang dikenal simpanannya akan ditolak saat dibaca.
    final validClub = !current.config.isSparing || current.config.clubOfPlayer(playerId) != null;
    assert(validClub, 'Pemain sparing yang dikembalikan wajib punya klub turnamen (K8, S1).');
    if (!validClub) return _rejected(null);
    const limit = TournamentConfig.maxPlayers;
    if (current.activePlayers.length >= limit) return _rejected('Maksimal $limit pemain aktif');
    return _committed(
      _commit(
        current.copyWith(withdrawn: {...current.withdrawnPlayerIds}..remove(playerId)),
        const CommitAction.other(),
      ),
    );
  }

  /// Mixed: tambah court di tengah turnamen (Kelola court, 08e–08g). Booking-nya mulai sekarang; court langsung
  /// dipakai kalau round terakhir masih berjalan dan cukup yang istirahat (logic.md §10).
  Future<CommitResult> addCourt({required String name, required int colorIndex, required int bookingMinutes}) {
    final current = state;
    final courts = current?.config.courts ?? const <Court>[];
    if (current == null || !current.canManageCourts || courts.length >= TournamentConfig.maxCourts) return _invalid();
    final now = ref.read(clockProvider)();
    final court = current.newCourt(
      id: const Uuid().v4(),
      name: TournamentLimits.clip(name.trim(), Court.maxNameLength).trimRight(),
      colorIndex: colorIndex,
      bookingMinutes: bookingMinutes,
      now: now,
    );
    return _commit(_placeCourt(current.withCourt(court), court.id, now), const CommitAction.other());
  }

  /// Detail court (08h–08k, tombol Simpan): [court] menggantikan court ber-id sama. Court yang sebelumnya tidak muat
  /// satu match lalu jadi muat saat round berjalan (dipesan ulang) langsung dipakai, sama dengan court baru.
  Future<CommitResult> updateCourt(Court court) {
    final current = state;
    if (current == null || !current.canManageCourts) return _invalid();
    final now = ref.read(clockProvider)();
    court = court.copyWith(name: TournamentLimits.clip(court.name, Court.maxNameLength).trimRight());
    final before = current.courtById(court.id);
    final wasAvailable = current.remainingBookingMinutes(before, now) >= current.config.matchDurationMinutes;
    return _commit(
      _placeCourt(current.withCourt(court), court.id, now, wasAvailable: wasAvailable),
      const CommitAction.other(),
    );
  }

  /// Hapus court (08h): match yang belum dimainkan di court itu ikut dihapus dan pemainnya kembali istirahat.
  Future<CommitResult> removeCourt(String courtId) {
    final current = state;
    if (current == null || !current.canRemoveCourt(courtId)) return _invalid();
    final n = current.roundCount;
    final removed = [
      for (final m in current.matches)
        if (m.courtId == courtId) m,
    ];
    final freed = [
      for (final m in removed) ...[...m.pair1.playerIds, ...m.pair2.playerIds],
    ];
    final next = _withCourts(current, [
      for (final c in current.config.courts)
        if (c.id != courtId) c,
    ]);
    return _commit(
      next.copyWith(
        tournament: next.tournament.copyWith(
          matches: [
            for (final m in next.matches)
              if (m.courtId != courtId) m,
          ],
        ),
        resting: freed.isEmpty
            ? null
            : {
                ...next.restingPlayerIdsByRound,
                n: [...?next.restingPlayerIdsByRound[n], ...freed],
              },
      ),
      const CommitAction.other(),
    );
  }

  /// Tukar pemain Mixed (PRD §15). False = tidak sah, state tidak berubah.
  Future<CommitResult> swapPlayer({required String matchId, required String outId, required String inId}) {
    final current = state;
    final next = current == null ? null : PlayerSwap.apply(current, matchId: matchId, outId: outId, inId: inId);
    if (next == null) return _invalid();
    return _commit(next, const CommitAction.other());
  }

  static ActiveTournament _withCourts(ActiveTournament active, List<Court> courts) => active.copyWith(
    tournament: active.tournament.copyWith(config: active.config.copyWith(courts: courts)),
  );

  static ActiveTournament _placeCourt(
    ActiveTournament next,
    String courtId,
    DateTime now, {
    bool wasAvailable = false,
  }) {
    final use = EndlessRoundGenerator.courtUse(next, courtId, now, wasAvailable: wasAvailable);
    if (use.use != CourtUse.now) return next;
    final match = EndlessRoundGenerator.courtMatch(next, courtId, use.players);
    final n = next.roundCount;
    final playing = {for (final p in use.players) p.id};
    return next.copyWith(
      tournament: next.tournament.copyWith(matches: [...next.matches, match]),
      resting: {
        ...next.restingPlayerIdsByRound,
        n: [
          for (final id in next.restingPlayerIdsByRound[n] ?? const <String>[])
            if (!playing.contains(id)) id,
        ],
      },
    );
  }

  /// Satu-satunya jalan mutator ke `state` (logic.md 22.4). Mode sendiri: `state = next` **sinkron** dan
  /// `SynchronousFuture` (jebakan 22.13 #3), auto-save + live ikut dari `state =` seperti 3.10. Mode bersama: tulisan ke
  /// relay lewat `sharedSyncProvider`; `state` baru berubah kalau diterima (I-CH1). [base] = turnamen yang diubah kalau
  /// bukan `state` (Lanjutkan dari slot terakhir).
  Future<CommitResult> _commit(ActiveTournament next, CommitAction action, {ActiveTournament? base}) {
    if (_readOnly) return _invalid();
    // Mode bersama hanya untuk turnamen yang diikuti sync (`LiveSession.tournamentId`); turnamen lain tetap mode sendiri.
    if (!ref.read(sharedSyncProvider) || !ref.read(sharedSyncProvider.notifier).covers(next.tournament.id)) {
      state = next;
      return SynchronousFuture(CommitResult.saved);
    }
    final from = base ?? state!;
    // Pengambilan berkala bisa sudah mengadopsi skor HP lain selama Input Skor terbuka: tanpa cek ini tulisan dengan
    // `rev` terbaru menimpanya diam-diam (19B, jebakan 22.13 #6).
    if (action case ScoreCommit(
      :final matchId,
      :final openedAs,
    ) when !matchUnchanged(openedAs, from.matchById(matchId))) {
      return SynchronousFuture(CommitResult.stale(ConflictOutcome.after(action, from, from)));
    }
    return ref.read(sharedSyncProvider.notifier).commit(base: from, next: next, action: action);
  }

  static Future<CommitResult> _invalid() => SynchronousFuture(CommitResult.invalid);

  /// Jawaban `addPlayer`/`reinstatePlayer` yang ditolak validasi (22.4 "Keputusan review CH-4"); tetap sinkron.
  static Future<({String? error, CommitResult result})> _rejected(String? error) =>
      SynchronousFuture((error: error, result: CommitResult.invalid));

  /// Membungkus jawaban commit untuk `addPlayer`/`reinstatePlayer`; sinkron kalau [commit] sinkron.
  static Future<({String? error, CommitResult result})> _committed(Future<CommitResult> commit) =>
      commit.then((r) => (error: null, result: r));

  /// [openedAs] = match saat Input Skor / sheet WO dibuka (22.4); kosong = match di `state` sekarang.
  Future<CommitResult> submitScore(String matchId, List<SetScore> sets, {MatchGame? openedAs}) =>
      _updateMatch(matchId, (m) => m.withScore(sets), openedAs);

  /// [reason] null menghapus alasan lama (alasan yang dilepas di sheet WO benar-benar hilang).
  Future<CommitResult> markWalkover(
    String matchId, {
    required String loserPairId,
    WoReason? reason,
    MatchGame? openedAs,
  }) => _updateMatch(matchId, (m) => m.asWalkover(loserPairId: loserPairId, reason: reason), openedAs);

  /// Kosongkan skor (PRD §17, logic.md §19.2). `invalid` = ditolak, state tidak berubah. Sengaja tidak lewat
  /// [_updateMatch]: jalur Grup + Gugur di sana menolak gugur tanpa pemenang, jadi Kosongkan gugur diam-diam gagal.
  Future<CommitResult> clearScore(String matchId, {MatchGame? openedAs}) =>
      _reset(matchId, ResetAction.clearScore, openedAs);

  /// Hapus WO: kembali ke skor lama kalau ada, kalau tidak Belum (Tidak dimainkan setelah diakhiri).
  Future<CommitResult> removeWalkover(String matchId, {MatchGame? openedAs}) =>
      _reset(matchId, ResetAction.removeWalkover, openedAs);

  Future<CommitResult> _reset(String matchId, ResetAction action, MatchGame? openedAs) {
    final current = state;
    final opened = openedAs ?? current?.matchById(matchId);
    if (current == null || opened == null || current.matchById(matchId) == null) return _invalid();
    final next = ScoreReset.apply(current, matchId, action);
    if (next == null) return _invalid();
    return _commit(next, CommitAction.score(matchId, opened));
  }

  Future<CommitResult> _updateMatch(String matchId, MatchGame Function(MatchGame) change, MatchGame? openedAs) {
    final current = state;
    final opened = openedAs ?? current?.matchById(matchId);
    if (current == null || opened == null || current.matchById(matchId) == null) return _invalid();
    final ActiveTournament? next;
    if (current.config.isGroupKnockout) {
      next = _groupKnockoutUpdate(current, matchId, change);
    } else {
      next = current.copyWith(
        tournament: current.tournament.copyWith(
          matches: [
            for (final m in current.matches)
              if (m.id == matchId) change(m) else m,
          ],
        ),
      );
    }
    if (next == null) return _invalid();
    return _commit(next, CommitAction.score(matchId, opened));
  }

  /// Grup + Gugur (logic.md §18.8, 18.10): null = ditolak, state tidak berubah. Skor grup terkunci setelah bagan
  /// (AC-G12); match bersisi tbd belum bisa diisi; ganti pemenang gugur dicek `flipCheck` sebelum mutasi (AC-G9), lalu
  /// pemenang maju lewat `resolve` di `state =` yang sama (jebakan #7).
  static ActiveTournament? _groupKnockoutUpdate(
    ActiveTournament current,
    String matchId,
    MatchGame Function(MatchGame) change,
  ) {
    final m = current.matchById(matchId);
    if (m == null || current.isGroupKnockoutLocked(m) || m.pair1.isTbd || m.pair2.isTbd) return null;
    final updated = change(m);
    if (m.phase is KnockoutPhase) {
      // Gugur selalu punya pemenang (I9): skor seri/kosong yang lolos dari Input Skor tidak boleh tersimpan.
      final winner = updated.winnerPairId;
      if (winner == null) return null;
      if (KnockoutBracket.flipCheck(current, matchId, winner) is FlipBlocked) return null;
    }
    final matches = [
      for (final x in current.matches)
        if (x.id == matchId) updated else x,
    ];
    return current.copyWith(
      tournament: current.tournament.copyWith(matches: KnockoutBracket.resolve(current.config, matches)),
    );
  }

  /// Grup + Gugur: "Buat bagan" (20g/20k, 23c–23g). [picks] = pilihan host per grup untuk slot yang seri (sheet
  /// 20i–20l), kosong kalau tidak ada; [wildcardPick] = pilihan host di `WildcardPick` 3 grup (16G-iii, 23f), kosong
  /// kalau tidak ada. Controller sendiri yang menurunkan [Seeding] (`GroupKnockoutRanking.bracketSeeding` → `build`), jadi layar
  /// tidak bisa mengoper seeding yang tidak sah. Semua match gugur (+ `wildcards` 3 grup) dalam satu `state =`;
  /// `invalid` = tidak berubah (belum boleh, atau pilihan tidak lengkap/tidak sah, AC-G7, AC-G25).
  Future<CommitResult> createBracket([Map<int, List<String>> picks = const {}, List<String> wildcardPick = const []]) {
    final current = state;
    if (current == null || !current.canCreateBracket) return _invalid();
    final seeding = GroupKnockoutRanking.bracketSeeding(current, picks, wildcardPick);
    if (seeding == null) return _invalid();
    final built = KnockoutBracket.build(current, seeding);
    // Config hasil build (3 grup: `wildcards`) dipasang di `state =` yang sama (security W3).
    return _commit(
      current.copyWith(
        tournament: current.tournament.copyWith(config: built.config, matches: [...current.matches, ...built.matches]),
      ),
      const CommitAction.other(),
    );
  }

  /// Format babak [round] (G16, 23o–23q). `invalid` = ditolak ([PlayoffFormat.formatLock], format bisa seri, atau
  /// babak tidak ada). Tanpa dialog; satu `state =`.
  Future<CommitResult> setPlayoffFormat(KnockoutRound round, ScoreFormat format) =>
      _setIfValid(state == null ? null : PlayoffFormat.withFormat(state!, round, format));

  /// Perebutan juara 3 Ada / Tidak ada (G16, 23r). `invalid` = ditolak ([PlayoffFormat.thirdPlaceLock]). Sesudah bagan
  /// match gugur disusun ulang dan pemenang maju dihitung (`resolve`) di `state =` yang sama.
  Future<CommitResult> setThirdPlace(bool thirdPlace) =>
      _setIfValid(state == null ? null : PlayoffFormat.withThirdPlace(state!, thirdPlace));

  Future<CommitResult> _setIfValid(ActiveTournament? next) {
    if (next == null) return _invalid();
    // Tanpa perubahan (mutator mengembalikan objek yang sama): tidak ada `state =`, jadi tidak ada simpan/live.
    if (identical(next, state)) return SynchronousFuture(CommitResult.saved);
    return _commit(next, const CommitAction.other());
  }

  /// Tutup turnamen aktif dan kembali ke keadaan awal. Hasilnya tidak dihapus,
  /// hanya pindah ke slot "turnamen terakhir selesai".
  /// Future-nya dikembalikan supaya test bisa menunggu tulisan ke device
  /// selesai; UI cukup memanggil dan langsung pindah layar.
  Future<void> close() async {
    if (_readOnly) return;
    final current = state;
    state = null;
    if (current == null) return;
    // Diset langsung, tidak menunggu tulisan ke device, supaya Beranda yang
    // dibuka sesudahnya sudah menampilkan kartu "Turnamen terakhir".
    ref.read(lastFinishedProvider.notifier).state = current;
    await _store.archiveActive(current);
  }

  /// Mixed dan Mexicano: lanjutkan turnamen yang sudah diakhiri / kehabisan waktu,
  /// tanpa mengulang. [from] diisi kalau turnamennya sudah ditutup (slot
  /// "turnamen terakhir"); kosong berarti turnamen aktif.
  ///
  /// [extraMinutes] per court id dihitung dari sekarang kalau booking-nya sudah
  /// lewat, bukan ditambahkan ke booking awal: court yang waktunya sudah lama
  /// habis tetap dapat jam penuh. Match yang dibatalkan saat "Akhiri" kembali menunggu skor.
  Future<CommitResult> resume(Map<String, int> extraMinutes, {ActiveTournament? from}) {
    final current = from ?? state;
    if (current == null || !current.config.mode.isEndless) return _invalid();
    // Turnamen yang sudah ditutup selalu boleh dibuka lagi, meski waktunya
    // masih ada (host bisa menekan "Selesai" tanpa "Akhiri" dulu).
    final now = ref.read(clockProvider)();
    if (from == null && !current.canResume(now)) return _invalid();

    final courts = [
      for (final c in current.config.courts)
        if ((extraMinutes[c.id] ?? 0) > 0) current.extendedBy(c, extraMinutes[c.id]!, now) else c,
    ];

    return _commit(
      current.copyWith(
        tournament: current.tournament.copyWith(
          isFinished: false,
          config: current.config.copyWith(courts: courts),
          matches: [
            for (final m in current.matches)
              if (m.status == MatchStatus.cancelled) m.copyWith(status: MatchStatus.pending) else m,
          ],
        ),
      ),
      const CommitAction.other(),
      base: current,
    );
  }

  /// Fixed: round tambahan setelah semua match terisi (sheet Tambah round, 06w). [extraMinutes] per court id ditambahkan
  /// ke booking seperti [resume]; jumlah round mengikuti sisa waktu, dibulatkan ke putaran penuh
  /// (`RoundRobinGenerator.extend`). [pairs] + [newPlayers] = hasil Atur pasangan (04f–04h): pemain pengganti masuk
  /// `config.players`, pemain yang tidak dipasangkan tidak ikut round tambahan tapi skornya tetap.
  Future<CommitResult> addRounds(
    Map<String, int> extraMinutes, {
    List<Pair>? pairs,
    List<Player> newPlayers = const [],
  }) {
    final current = state;
    if (current == null || !current.canAddRounds || current.config.players.length >= TournamentLimits.maxPlayersToAdd) {
      return _invalid();
    }
    final now = ref.read(clockProvider)();
    // Pemain baru masuk config dulu: klub pasangan sparing dibaca dari anggotanya.
    final config = current.config.copyWith(
      players: newPlayers.isEmpty ? null : [...current.config.players, ...newPlayers],
      fixedPairs: pairs,
    );

    final List<MatchGame> added;
    var byes = const <int, String>{};
    var resting = const <int, List<String>>{};
    final int putaran;
    if (config.isSparing) {
      final clubs = _sparingPairs(current.config, config, newPlayers);
      if (clubs == null) return _invalid();
      final extra = SparingFixedGenerator.extraRounds(
        current,
        now,
        club1: clubs.club1,
        club2: clubs.club2,
        extraMinutes: extraMinutes,
      );
      (added, resting, putaran) = (extra.schedule.matches, extra.schedule.restingPairIdsByRound, extra.units);
    } else {
      final extra = RoundRobinGenerator.extraRounds(current, now, extraMinutes: extraMinutes, pairs: pairs);
      (added, byes, putaran) = (extra.schedule.matches, extra.schedule.byePairIdByRound, extra.putaran);
    }
    // Fit 0 (tidak ada court yang muat satu round): keadaan sah, tidak ada yang dibuat.
    if (added.isEmpty) return _invalid();
    // Putaran penuh bisa melewati round 1000 (payload buatan): round itu tidak terbaca lagi, jadi jangan ditulis.
    if (added.any((m) => m.roundNumber > TournamentConfig.maxRoundNumber)) return _invalid();

    final courts = [
      for (final c in current.config.courts)
        if ((extraMinutes[c.id] ?? 0) > 0) current.extendedBy(c, extraMinutes[c.id]!, now) else c,
    ];
    return _commit(
      current.copyWith(
        tournament: current.tournament.copyWith(
          config: config.copyWith(courts: courts),
          matches: [...current.matches, ...added],
        ),
        byes: {...current.byePairIdByRound, ...byes},
        restingPairs: {...current.restingPairIdsByRound, ...resting},
        extraPutaran: current.extraPutaran + putaran,
      ),
      const CommitAction.other(),
    );
  }

  /// Fixed sparing (logic.md §13.3, K5): pasangan per klub untuk round tambahan, urut [next] `fixedPairs`; satuannya
  /// blok KPK(p1, p2) match dan `extraPutaran` = jumlah satuan. Atur pasangan per klub (14o) yang melanggar S1/S2 atau
  /// mengosongkan satu klub = bug pemanggil: assert di debug supaya tidak tampak sebagai "Buat R… tidak terjadi
  /// apa-apa", null di rilis karena simpanan yang melanggarnya terbaca null saat resume (docs/data.md → Sparing).
  ({List<Pair> club1, List<Pair> club2})? _sparingPairs(
    TournamentConfig current,
    TournamentConfig next,
    List<Player> newPlayers,
  ) {
    final clubs = next.clubs!;
    final unclubbed = newPlayers.any((p) => current.clubById(p.clubId) == null);
    assert(!unclubbed, 'Pemain baru sparing wajib berklub (S1)');
    if (unclubbed) return null;
    final club1 = next.pairsOfClub(clubs[0].id), club2 = next.pairsOfClub(clubs[1].id);
    final mixed = club1.length + club2.length != (next.fixedPairs ?? const []).length;
    assert(!mixed, 'Pasangan sparing harus dua anggota yang dikenal dari satu klub (S2)');
    if (mixed) return null;
    final empty = club1.isEmpty || club2.isEmpty;
    assert(!empty, 'Tiap klub minimal 1 pasangan');
    if (empty) return null;
    return (club1: club1, club2: club2);
  }

  /// Hentikan turnamen: match yang belum dimainkan ditandai "tidak dimainkan"
  /// supaya tidak ikut hitungan ranking.
  Future<CommitResult> finishNow() {
    final current = state;
    if (current == null) return _invalid();
    final t = current.tournament;
    return _commit(
      current.copyWith(
        tournament: t.copyWith(
          isFinished: true,
          matches: [
            for (final m in t.matches)
              if (m.status == MatchStatus.pending) m.copyWith(status: MatchStatus.cancelled) else m,
          ],
        ),
      ),
      const CommitAction.other(),
    );
  }

  /// Versi relay yang diterima/diambil untuk turnamen di slot aktif (22.4, hanya dipanggil `SharedSyncController`):
  /// tanpa kirim. Lewat `state =` biasa supaya auto-save menyimpannya dan `_configOwner` mencatat config hasil decode
  /// (jebakan 22.13 #4).
  void adoptRemote(ActiveTournament next) {
    if (!_readOnly) state = next;
  }

  /// Versi relay untuk turnamen di slot terakhir (22.4a): slot aktif tidak disentuh. Co-host Lanjutkan (diakhiri →
  /// tidak) saat slot aktif kosong = turnamen kembali aktif, efeknya sama dengan [resume] `from:` dari Beranda.
  Future<void> adoptArchived(ActiveTournament next) async {
    if (_readOnly) return;
    final last = ref.read(lastFinishedProvider);
    final reopened = state == null && (last?.tournament.isFinished ?? false) && !next.tournament.isFinished;
    if (reopened) {
      state = next;
      return;
    }
    ref.read(lastFinishedProvider.notifier).state = next;
    await _store.saveLastFinished(next);
  }

  /// Pelepasan setelah serah host (22.8a langkah 2): turnamen [tournamentId] dihapus dari slot aktif (tanpa arsip) dan
  /// slot terakhir. Keduanya dicek: setelah Lanjutkan dari Beranda id yang sama ada di dua slot.
  Future<void> release(String tournamentId) async {
    if (_readOnly) return;
    if (state?.tournament.id == tournamentId) {
      state = null;
      await _store.clearActive();
    }
    if (ref.read(lastFinishedProvider)?.tournament.id == tournamentId) {
      ref.read(lastFinishedProvider.notifier).state = null;
      await _store.saveLastFinished(null);
    }
  }
}

/// Turnamen terakhir yang sudah ditutup (tombol "Selesai" di layar Bagikan).
/// Mode Mixed bisa dilanjutkan dari kartu di Beranda.
final lastFinishedProvider = StateProvider<ActiveTournament?>(
  (ref) => ref.read(tournamentStoreProvider).loadLastFinished(),
);

final tournamentProvider = NotifierProvider<TournamentController, ActiveTournament?>(TournamentController.new);

/// Metode peringkat yang sedang dipilih host di layar Peringkat. Dipakai
/// bersama layar Detail Pemain dan Share supaya urutannya tidak berbeda-beda.
/// Awalnya mengikuti format skor ([RankingCalculator.defaultMethod]); karena hanya id + format yang ditonton,
/// pilihan host bertahan selama turnamen dan kembali ke default saat turnamen berganti atau app dibuka ulang.
final rankingMethodProvider = StateProvider<RankingMethod>((ref) {
  final (_, format) = ref.watch(tournamentProvider.select((a) => (a?.tournament.id, a?.config.format)));
  return format == null ? RankingMethod.totalGames : RankingCalculator.defaultMethod(format);
});

/// Baris peringkat siap tampil: per pemain di mode Mixed, per pasangan di mode
/// Fixed. Dibaca layar Peringkat, Detail Pemain, dan Share supaya nomor urut
/// yang sama muncul di ketiganya.
final standingEntriesProvider = Provider<List<StandingEntry>>((ref) {
  final active = ref.watch(tournamentProvider);
  if (active == null) return const [];
  // Grup + Gugur: peringkat akhir dari babak (logic.md §18.9); `standingsProvider` (satu format) tidak berlaku di sini.
  if (active.config.isGroupKnockout) return GroupKnockoutRanking.finalEntries(active);
  return standingEntries(
    standings: ref.watch(standingsProvider),
    method: ref.watch(rankingMethodProvider),
    fixedPairs: active.config.mode == PartnerMode.fixed ? active.standingPairs : null,
  );
});

/// Klasemen turnamen aktif menurut [rankingMethodProvider].
final standingsProvider = Provider<List<PlayerStanding>>((ref) {
  final active = ref.watch(tournamentProvider);
  if (active == null) return const [];
  return RankingCalculator.rank(
    players: active.config.players,
    matches: active.matches,
    method: ref.watch(rankingMethodProvider),
    format: active.config.format,
  );
});

/// Grup + Gugur: satu tabel per grup (Klasemen fase grup 20d, 22b; Detail GU13). Kosong di turnamen lain.
final groupTablesProvider = Provider<List<GroupTable>>((ref) {
  final active = ref.watch(tournamentProvider);
  if (active == null || !active.config.isGroupKnockout) return const [];
  return GroupKnockoutRanking.groupTables(active);
});

/// Group - Playoff: siapa lolos per grup + pilihan host yang dibutuhkan (sheet Buat bagan 20i–20l, 23c, 23e). null
/// kalau Buat bagan belum/tidak tersedia (`canCreateBracket`).
final qualifierPlanProvider = Provider<QualifierPlan?>((ref) {
  final active = ref.watch(tournamentProvider);
  if (active == null || !active.canCreateBracket) return null;
  return GroupKnockoutRanking.qualifierPlan(active);
});

/// Pilihan host per grup di sheet Buat bagan (kunci [seedingPlanProvider]); kesamaan per isi, bukan per objek, supaya
/// provider tidak dihitung ulang tiap build.
@immutable
class BracketPicks {
  final Map<int, List<String>> picks;
  const BracketPicks([this.picks = const {}]);

  @override
  bool operator ==(Object other) =>
      other is BracketPicks &&
      other.picks.length == picks.length &&
      picks.entries.every((e) => listEquals(other.picks[e.key], e.value));

  @override
  int get hashCode =>
      Object.hashAllUnordered([for (final e in picks.entries) Object.hash(e.key, Object.hashAll(e.value))]);
}

/// Group - Playoff: juara J1–J3 + kandidat wildcard + `WildcardPick` setelah pilihan grup [BracketPicks] (23c, 23e,
/// 23f). 2/4 grup: `champions`/`candidates` kosong dan `seeding` langsung. null = Buat bagan tidak tersedia atau pilihan
/// grup belum lengkap (bagian wildcard baru muncul setelah lengkap, asumsi 21.12 #2).
final seedingPlanProvider = Provider.autoDispose.family<SeedingPlan?, BracketPicks>((ref, picks) {
  final active = ref.watch(tournamentProvider);
  if (active == null || !active.canCreateBracket) return null;
  return GroupKnockoutRanking.seedingPlanFor(active, picks.picks);
});

/// Group - Playoff: pratinjau bagan sebelum Buat bagan (slot kode 23s–23u, keputusan 153–154). Kosong setelah bagan
/// dibuat (bagan memakai match tersimpan) dan di turnamen lain.
final bracketPreviewProvider = Provider<List<KnockoutPreviewSlot>>((ref) {
  final active = ref.watch(tournamentProvider);
  if (active == null || !active.config.isGroupKnockout || active.hasBracket) return const [];
  return KnockoutBracket.preview(active);
});

/// Group - Playoff: kunci sheet Playoff / format babak / Perebutan juara 3 (23n–23r). null di turnamen lain.
final playoffLocksProvider = Provider<PlayoffLocks?>((ref) {
  final active = ref.watch(tournamentProvider);
  if (active == null || !active.config.isGroupKnockout) return null;
  return PlayoffFormat.locks(active);
});
