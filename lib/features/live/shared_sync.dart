import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../services/live/co_host.dart';

/// Ambil + kirim turnamen bersama host dan co-host (logic.md 22.5). State = mode bersama; false = mode sendiri (3.10):
/// `_commit` langsung `state = next` tanpa relay.
///
/// Kerangka CH-4: selalu mode sendiri. CH-5 mengisi ambil 10 detik, adopsi (`adoptRemote` / `adoptArchived`), dan
/// [commit].
class SharedSyncController extends Notifier<bool> {
  @override
  bool build() => false;

  /// Hanya dipanggil `TournamentController._commit` di mode bersama (jebakan 22.13 #2). Diterima → sync sendiri yang
  /// memasang [next] lewat `adoptRemote`/`adoptArchived` (I-CH1), lalu `saved`.
  Future<CommitResult> commit({
    required ActiveTournament base,
    required ActiveTournament next,
    required CommitAction action,
  }) => throw UnimplementedError('Mode bersama belum ada (CH-5)');
}

final sharedSyncProvider = NotifierProvider<SharedSyncController, bool>(SharedSyncController.new);
