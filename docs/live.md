# Live score (2.5.0)

Pemilik: tech-lead (deploy relay: tech-infra). Baca kalau menyentuh `relay/`, `services/live/`, `features/live/`, atau
mode baca saja penonton. Keputusan host 2026-10-24 (frame 06c/06d/06i, 12a–12o; PRD §5.11; aturan rinci
`design/spec/logic.md` §11).

Host membagikan link `asepsugi.github.io/match-addict/#/live/KODE`; pemain lain melihat Jadwal, Klasemen, Detail di
browser, baca saja, Fixed dan Mixed. Preview link WhatsApp generik "Mabar": GitHub Pages statis, tidak bisa OG tag per
turnamen.

**Co-host 3.11.0** (keputusan 163–184, spec `design/spec/logic.md` §22, bagian "Co-host" di bawah). Tanpa co-host,
perilaku host sama persis dengan 3.10 (AC-CH1).

## Relay

- **Tanpa database**: `relay/src/index.js` (Cloudflare Worker + satu Durable Object per kode, paket gratis) hanya
  memegang salinan JSON `TournamentCodec` terakhir, terhapus 3 hari setelah kiriman terakhir. Kode relay JavaScript, di
  luar app Flutter.
- Deploy dari `relay/`: `npm install`, `npx wrangler login` (akun Cloudflare host), `npm run deploy`. URL produksi
  `https://mabar-live.mabar-live.workers.dev` (subdomain workers.dev akun = `mabar-live`) = `LiveRelay.url`
  (`lib/services/live/live_relay.dart`, bisa diganti `--dart-define=LIVE_RELAY=…`).
- Uji relay: `npm run dev` (port 8790; 8787 dipakai proses lain di Mac host) lalu `npm run smoke` (`relay/smoke.sh`;
  `BASE=<url produksi>` untuk hasil deploy). Relay tidak ikut `flutter test`/CI.

## App

- `services/live/live_relay.dart` — klien HTTP (`package:http`) + `LiveSession` (kode, token rahasia, `sentAt`). Sesi
  disimpan di box Hive yang sama, kunci `live` (`TournamentStore.loadLive/saveLive`). Token tidak pernah ikut isi.
- `features/live/live_host_controller.dart` — `liveHostProvider`, didengar `MabarApp` supaya hidup sepanjang app. Live
  = sesi milik turnamen aktif; setiap perubahan `tournamentProvider` dikirim utuh, satu kiriman sekaligus (perubahan
  selama itu dikirim sesudahnya), gagal → "Menunggu internet" + coba lagi 30 detik. "Selesai" tidak menghentikan live
  (resume dari Beranda melanjutkan kode yang sama); turnamen dibuang ("Hapus & mulai baru") → DELETE. Relay 404/403 →
  sesi dibuang.
- `features/live/live_view_controller.dart` — halaman penonton. `main()` membaca `#/live/KODE` (`LiveRelay.codeIn`);
  kalau ada, `liveCodeProvider` di-override dan `tournamentProvider` = `LiveTournamentController` (salinan relay), Hive
  penonton **tidak dibuka**. Layar memakai `ref.watch(liveCodeProvider) != null` sebagai tanda baca saja (Jadwal Fixed/
  Mixed tanpa ⋯/kembali/Isi skor/Batalkan/Buat, Klasemen tanpa Bagikan); jangan pakai `liveViewProvider` untuk itu
  karena ia berubah tiap pengecekan. Cek tiap 10 detik (1 menit setelah Final), berhenti saat halaman tidak terlihat
  (`AppLifecycleListener`), dua gagal → "Offline", 404 → "Live tidak ditemukan".
- `features/live/live_score.dart` — item menu, dialog mulai, `LiveScoreSheet`, `LiveTag`; `live_screen.dart` — rute
  `/live/:code`; `open_home*.dart` — "Buka Match Addict" memuat ulang web tanpa fragment (mode penonton dipasang sekali
  di `main()`; titik sentuh platformnya di `docs/infra.md`).
- Mixed: mengetuk tab round terakhir menyimpan `null`, jadi penonton yang mengikuti round terakhir ikut pindah saat
  round baru muncul. ⋯ Fixed setelah diakhiri tetap aktif (menunya berisi Live score).

## Co-host (3.11.0)

- Relay R1–R18 (tabel 22.3): token co-host per slot (maks 2) + PIN 4 angka (5 salah → link mati), sesi tab `S` 24 jam
  di relay, `If-Match`/`rev` + amplop 412, takeover, serah host dua tahap (`handover` 20 detik, klaim R17), `gen` per
  DO. Daftar rute tetap di Worker **dan** DO; semua handler DO atomik (get → cek → satu `put`); body terbatas,
  `Cache-Control: no-store`. Smoke `relay/smoke.sh` memuat semua baris relay 22.12 + SEC-1…SEC-7.
- App: semua mutasi turnamen lewat `_commit` (`tournament_controller.dart`, 22.4) — mode sendiri sinkron seperti 3.10,
  mode bersama menulis lewat `SharedSyncController` (`features/live/shared_sync.dart`; cek sempit `RemoteCheck` di HP
  host, adopsi lewat `adoptRemote`). Co-host: rute `#/co/KODE-T`, `CoHostSession` (PIN, sesi `sessionStorage`
  `mabar.cohost.<KODE>`), Hive hanya lewat `CoHostStore` (baca saja sampai klaim). Serah: `HandoverController`
  (`features/live/handover.dart`), urutan simpan 22.8a, `claimUndo`. "Buka di browser" (Instagram Android saja) =
  link `#/host/` dibuat saat diketuk (`open_external*.dart`, `services/live/in_app_browser.dart`).
- Aturan murni (`CoHostRules`, `RemoteCheck`, `HandoverRules`, `ConflictOutcome`): `lib/services/live/co_host.dart`.
- Jebakan: `logic.md` 22.13 (35 butir). Hasil uji web dua origin: kepala `docs/tasks.md` (CH-11).

## Test

`test/services/live_score_test.dart` (relay tiruan `FakeRelay` di atas `MockClient`; timer lewat `testWidgets`),
golden `test/hifi/screens/live_test.dart` (+ 12f/12i di `jadwal_fixed_test.dart`, fixture `live_fixture.dart`).
Co-host: `test/services/fake_relay.dart` (R1–R18), `live_relay_test.dart`, `co_host_rules_test.dart`,
`remote_check_property_test.dart`, `co_host_handover_test.dart`, `co_host_flow_test.dart` (AC-CH14/14a, 19L), golden 24*.
