import 'package:match_addict/services/live/co_host.dart';

/// Nilai balik mutator `TournamentController` di mode sendiri dibaca **sinkron** (logic.md 22.4 "Test lama"): pengganti
/// `bool` 3.10, `true` = `saved`, `false` = `invalid`. Gagal kalau Future-nya tidak sinkron (bukan `SynchronousFuture`)
/// atau hasilnya selain keduanya: mode sendiri tidak mengenal hasil lain.
bool wasSaved(Future<CommitResult> result) {
  CommitResult? value;
  result.then((r) => value = r);
  final r = value;
  if (r == null) throw StateError('Mutator mode sendiri wajib SynchronousFuture (22.4)');
  if (r is! CommitSaved && r is! CommitInvalid) throw StateError('Mode sendiri hanya saved/invalid, dapat $r');
  return r is CommitSaved;
}

/// Pesan validasi `addPlayer`/`reinstatePlayer` (22.4 "Keputusan review CH-4"): pengganti `String?` 3.10, dibaca sinkron
/// seperti [wasSaved]. `null` = tidak ada pesan (berhasil atau ditolak diam-diam).
String? errorOf(Future<({String? error, CommitResult result})> result) {
  ({String? error, CommitResult result})? value;
  result.then((r) => value = r);
  final r = value;
  if (r == null) throw StateError('Mutator mode sendiri wajib SynchronousFuture (22.4)');
  return r.error;
}
