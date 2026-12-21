import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/mabar_theme.dart';
import '../../../core/widgets/mabar_controls.dart';
import '../../../core/widgets/mabar_group.dart';
import '../../../core/widgets/mabar_inputs.dart';
import '../../../core/widgets/mabar_layers.dart';
import '../../../models/models.dart';
import '../../../services/live/co_host.dart';
import '../../../services/storage/tournament_limits.dart';
import '../../live/commit_feedback.dart';
import '../tournament_controller.dart';

/// Sheet 08a "Kelola pemain" (Mixed) — tambah, keluarkan, atau kembalikan pemain tanpa mengulang
/// turnamen; berlaku mulai round berikutnya. Keluarkan langsung tanpa konfirmasi: bisa dibatalkan lewat
/// Kembalikan, dan skornya tetap dihitung.
Future<void> showManagePlayersSheet(BuildContext context) {
  final next = (ProviderScope.containerOf(context).read(tournamentProvider)?.roundCount ?? 0) + 1;
  return showMabarSheet<void>(
    context,
    title: 'Kelola pemain',
    subtitle: 'Berlaku mulai R$next',
    builder: (_) => const _ManagePlayers(),
  );
}

class _ManagePlayers extends ConsumerStatefulWidget {
  const _ManagePlayers();

  @override
  ConsumerState<_ManagePlayers> createState() => _ManagePlayersState();
}

class _ManagePlayersState extends ConsumerState<_ManagePlayers> {
  final _name = TextEditingController();
  String? _error;
  // Sparing: klub tujuan pemain baru, tanpa pilihan awal (AC-S12).
  String? _clubId;

  /// Menunggu relay (mode bersama): tombol mati, sheet tidak bisa ditutup. Mode sendiri sinkron: tidak pernah true.
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  TournamentController get _controller => ref.read(tournamentProvider.notifier);

  /// Hasil non-`saved`: toast, dan sheet menutup kalau aksinya sudah tidak berlaku (bentrok, dicabut, PIN).
  void _settle(CommitResult result) {
    if (!mounted) return;
    if (settleCommit(context, ref, result) == CommitOutcome.close) Navigator.pop(context);
  }

  Future<CommitResult> _wait(Future<CommitResult> commit) => awaitCommit(commit, (w) {
    if (mounted) setState(() => _saving = w);
  });

  Future<void> _add() async {
    if (_saving) return;
    String? error;
    final result = await _wait(
      _controller.addPlayer(_name.text, clubId: _clubId).then((r) {
        error = r.error;
        return r.result;
      }),
    );
    if (!mounted) return;
    setState(() => _error = error);
    // `invalid` tanpa pesan = penjaga batas (A-7): sama dengan 3.10, isian dikosongkan.
    if (error == null && (result is CommitSaved || result is CommitInvalid)) _name.clear();
    if (result is! CommitSaved) _settle(result);
  }

  Future<void> _reinstate(String id) async {
    if (_saving) return;
    String? error;
    final result = await _wait(
      _controller.reinstatePlayer(id).then((r) {
        error = r.error;
        return r.result;
      }),
    );
    if (!mounted) return;
    setState(() => _error = error);
    if (result is! CommitSaved) _settle(result);
  }

  Future<void> _withdraw(String id) async {
    if (_saving) return;
    final result = await _wait(_controller.withdrawPlayer(id));
    if (result is! CommitSaved) _settle(result);
  }

  Widget _playerRow(ActiveTournament active, Player p) {
    if (active.withdrawnPlayerIds.contains(p.id)) {
      return MabarRow(
        padded: true,
        titleWidget: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.name,
              style: MabarType.body.copyWith(color: MabarColors.faint, decoration: TextDecoration.lineThrough),
            ),
            const Text('Keluar', style: MabarType.caption),
          ],
        ),
        // Mexicano: sudah melewatkan round → tanpa aksi (keputusan 29, 16g). Disembunyikan, bukan dicegat lewat nilai
        // balik `reinstatePlayer`, karena null berarti sukses maupun ditolak.
        trailing: active.canReinstate(p.id)
            ? MabarRowAction(label: 'Kembalikan', restore: true, onPressed: () => _reinstate(p.id))
            : null,
      );
    }
    return MabarRow(
      title: p.name,
      trailing: MabarRowAction(label: 'Keluarkan', onPressed: active.canWithdraw(p.id) ? () => _withdraw(p.id) : null),
    );
  }

  @override
  void initState() {
    super.initState();
    // Tambah mati sampai nama terisi (sparing), jadi tombol perlu tahu isian berubah.
    _name.addListener(() => setState(() {}));
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(tournamentProvider);
    if (active == null) return const SizedBox.shrink();
    final clubs = active.config.clubs;

    final activeCount = active.activePlayers.length;
    final withdrawn = active.withdrawnPlayerIds;
    final small = MabarType.caption.copyWith(color: MabarColors.ink3);
    // Mexicano: pemain tidak bisa ditambah (keputusan 27, 16f), jadi tanpa kotak nama, Tambah, dan catatan di bawahnya.
    final canAdd = active.config.mode == PartnerMode.mixed;

    return PopScope(
      canPop: !_saving,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canAdd) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: MabarField(
                    controller: _name,
                    hint: 'Nama pemain baru',
                    error: _error != null,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    // Enter = Tambah; isian tetap fokus untuk nama berikutnya.
                    onSubmitted: (_) => _add(),
                  ),
                ),
                const SizedBox(width: 8),
                // Sama tinggi dengan kolom nama di sebelahnya.
                // Sparing, nama terisi tapi klub belum dipilih: tombol mati menulis alasannya (15z2, C-10).
                MabarButton(
                  label: clubs != null && _clubId == null && _name.text.trim().isNotEmpty ? 'Pilih klub' : 'Tambah',
                  expand: false,
                  height: 48,
                  // A-7: mati di batas pemain total (tanpa teks baru).
                  onPressed:
                      active.config.players.length >= TournamentLimits.maxPlayersToAdd ||
                          (clubs != null && (_clubId == null || _name.text.trim().isEmpty))
                      ? null
                      : _add,
                ),
              ],
            ),
            if (clubs != null) ...[
              const SizedBox(height: 10),
              MabarChipWrap(
                children: [
                  for (final c in clubs)
                    MabarChip(label: c.name, selected: _clubId == c.id, onTap: () => setState(() => _clubId = c.id)),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  _error!,
                  style: small.copyWith(color: MabarColors.clay, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            const SizedBox(height: 16),
          ],
          if (clubs == null)
            MabarSection(
              header: MabarGroupLabel(
                withdrawn.isEmpty
                    ? '$activeCount pemain aktif'
                    : '$activeCount pemain aktif · ${withdrawn.length} keluar',
              ),
              child: MabarGroup(
                color: MabarColors.paper,
                children: [for (final p in active.config.players) _playerRow(active, p)],
              ),
            )
          else
            for (final club in clubs) ...[
              Builder(
                builder: (_) {
                  final members = [
                    for (final p in active.config.players)
                      if (p.clubId == club.id) p,
                  ];
                  final out = members.where((p) => withdrawn.contains(p.id)).length;
                  final activeInClub = members.length - out;
                  // Keluarkan mati karena klub (bukan karena total 4): alasannya di bawah daftar klub itu. Batasnya dari
                  // `canWithdraw`, tidak dihitung ulang di sini.
                  final clubBlocked =
                      activeCount > 4 && members.any((p) => !withdrawn.contains(p.id) && !active.canWithdraw(p.id));
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MabarSection(
                        header: MabarGroupLabel(
                          out == 0
                              ? '${club.name} · $activeInClub aktif'
                              : '${club.name} · $activeInClub aktif · $out keluar',
                        ),
                        child: MabarGroup(
                          color: MabarColors.paper,
                          children: [for (final p in members) _playerRow(active, p)],
                        ),
                      ),
                      if (clubBlocked) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text('Butuh minimal 2 pemain per klub', style: small),
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                  );
                },
              ),
            ],
          if (activeCount <= 4) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Butuh minimal 4 pemain', style: small),
            ),
          ],
        ],
      ),
    );
  }
}
