import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/live/tab_session.dart';
import '../../services/storage/tournament_store.dart';

// Penanda mode co-host (22.7) di berkas sendiri supaya `live_host_controller.dart`, `handover.dart`, dan
// `co_host_session.dart` bisa membacanya tanpa saling mengimpor (keputusan review CH-7).

/// Link co-host `#/co/KODE-T` yang dibaca `main()` (22.7). Null = bukan mode co-host (app biasa, host, penonton).
/// Setelah promosi serah link tetap terisi (dipasang sekali sebagai override); peran host dibaca dari
/// [coHostPromotedProvider].
final coHostLinkProvider = Provider<({String code, String token})?>((ref) => null);

/// HP co-host sudah dipromosikan jadi host lewat klaim serah (22.8a langkah 5). Sebelum itu HP co-host tidak boleh
/// memulai live atau mengundang (security #1) dan perannya tidak pernah host.
final coHostPromotedProvider = StateProvider<bool>((ref) => false);

/// Sesi tab co-host (`sessionStorage`, 22.7a); di-override test dengan [MemoryTabSession].
final tabSessionProvider = Provider<TabSession>((ref) => TabSession.browser());

/// Klaim serah tertunda saat boot (22.8a langkah 6, `docs/data.md` → Klaim tertunda): `TournamentStore` Hive asli untuk
/// diperiksa ulang; app sendiri memakai salinan memori pra-klaim. Null = tidak tertunda.
final pendingClaimStoreProvider = Provider<TournamentStore?>((ref) => null);

/// Klaim tertunda = baca saja: `TournamentController` menolak semua mutator, layar menyembunyikan kontrol tulis (CH-9).
final claimPendingProvider = Provider<bool>((ref) => ref.watch(pendingClaimStoreProvider) != null);
