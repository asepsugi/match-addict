import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/live/co_host.dart';
import 'co_host_mode.dart';
import 'co_host_session.dart';
import 'live_view_controller.dart';
import 'shared_sync.dart';

/// Peran HP ini terhadap turnamen yang tampil (22.7).
enum AppRole { host, coHost, viewer }

/// Wewenang per tombol dari satu tabel murni [CoHostRules] (keputusan 169). Aksi di luar wewenang tidak tampil (C10).
class Capabilities {
  final AppRole role;
  const Capabilities(this.role);

  static const host = Capabilities(AppRole.host);
  static const coHost = Capabilities(AppRole.coHost);
  static const viewer = Capabilities(AppRole.viewer);

  /// Penonton tidak punya aksi apa pun, termasuk Bagikan dan Cara kerja (keputusan review CH-7: penonton 3.10 tidak
  /// punya keduanya). Membuka Klasemen/Detail bukan aksi dan tidak digerbang di sini.
  bool can(CoHostAction action) => switch (role) {
    AppRole.host => CoHostRules.allows(CoHostRole.host, action),
    AppRole.coHost => CoHostRules.allows(CoHostRole.coHost, action),
    AppRole.viewer => false,
  };

  bool get readOnly => role == AppRole.viewer;
}

/// Pengganti cek `liveCodeProvider != null` di layar (CH-9). Mode co-host: co-host hanya selama sync `live` (offline
/// tetap co-host: kirim menjawab "Tidak ada internet"); `revoked`/`dead`/`versionMismatch`/`gone`/`unreadable`, layar
/// PIN, dan sebelum masuk = penonton. Host hanya setelah promosi serah (CH-13) atau sync berperan host; sesi live di
/// memori tidak dipercaya sebagai tanda host (security #1).
final capabilitiesProvider = Provider<Capabilities>((ref) {
  if (ref.watch(liveCodeProvider) != null) return Capabilities.viewer;
  if (ref.watch(coHostLinkProvider) == null) return Capabilities.host;
  if (ref.watch(coHostPromotedProvider)) return Capabilities.host;
  final (phase, notice) = ref.watch(coHostSessionProvider.select((s) => (s.phase, s.notice)));
  final view = ref.watch(sharedSyncViewProvider);
  // Masuk sebagai penonton (dicabut / link mati) tetap penonton sebelum ambil pertama memastikan statusnya.
  if (phase != CoHostPhase.joined || notice != null || view == null) return Capabilities.viewer;
  if (view.role == SyncRole.host) return Capabilities.host;
  return view.status == SyncStatus.live ? Capabilities.coHost : Capabilities.viewer;
});
