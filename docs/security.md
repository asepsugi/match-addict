# Security — model ancaman & risiko diterima

Pemilik: temuan dari agen security, ditulis main session / tech-lead. Baca kalau menyentuh decode simpanan/payload,
live/relay, atau menambah dependensi.

## Batas kepercayaan (per 3.2.0, review 2026-11-11)

- **Relay live** (`relay/`, `docs/live.md`): tanpa database dan tanpa auth untuk membuat room (keputusan lama, payload
  ≤ 256 KB). Ubah/hapus room butuh token Bearer (di-hash). Penonton hanya GET; host tidak pernah men-decode isi relay,
  jadi penonton tidak bisa memengaruhi HP host.
- **Input tak tepercaya yang realistis**: room buatan sendiri yang link `#/live/KODE`-nya disebar. Dampaknya terbatas
  pada tab penonton itu; mode penonton tidak membuka Hive.
- **Decode** (`tournament_codec.dart`): data rusak/jahat → null tanpa crash. Review 3.2.0 menguji 20 bentuk sparing jahat
  (→ null) dan 10 bentuk janggal yang lolos decode (aman di skor klub, klasemen, istirahat per klub); test tetap di
  `test/services/sparing_codec_test.dart`.
- Assert invariant sparing (S1/S2/S4) di controller dan `club_score.dart` punya penjaga `return`/`continue` di rilis.

## Risiko diterima / tindak lanjut (bukan penahan rilis 3.2.0)

| # | Tingkat | Risiko | Tindak lanjut |
|---|---|---|---|
| 1 | Rendah | Cek bentuk sparing saat encode hanya `assert` (`tournament_codec.dart:28-31`): bug mutator di masa depan bisa menyimpan payload yang ditolak decode dan menimpa simpanan sah terakhir (turnamen "hilang" saat resume). | **Selesai 3.3.2**: `canEncode` di rilis; gagal → store/live melewati tulisan (`docs/data.md`). |
| 2 | Info | Id pemain duplikat lintas klub lolos decode → tampil di dua tabel (hanya tab penonton room penyerang). | **Selesai 3.6.1**: decode (dan encode) sparing menolak id pemain duplikat. |
| 3 | Info | Nama klub tanpa batas panjang saat baca; semua tampilan `maxLines` + elipsis, caption teks biasa. | Tidak perlu. |
| 4 | Info (sejak 2.5.0) | `roundNumber` raksasa (mis. 10⁹) di payload live membuat tab penonton membeku (`latePlayerIds`, `currentRound` mengulang 1..roundCount). Tidak memengaruhi host/data. | **Selesai 3.3.2**: decode (dan encode) menolak `roundNumber` di luar 1..1000. |

## Grup + Gugur (3.8.0 — dari GG-0 dba, dicek di rilis GG-11 2026-11-17)

Bentuk dan aturan baca GR1–GR17: `docs/data.md` → Grup + Gugur. Yang wajib dijaga di kode dan review:

| # | Butir | Penjaga |
|---|---|---|
| G1 | Permukaan decode baru: id kembar, `phase` tak dikenal, indeks grup di luar jangkauan, `null` di sisi match | GR1–GR17 → `decode` null; widget tidak pernah menerima sisi tbd di luar pending/cancelled |
| G2 | Jumlah match gugur dari payload | GR12 (≤ 8); `resolve` tanpa loop terbuka |
| G3 | Pasangan lolos tidak sesuai klasemen (pilihan host) tidak bisa diverifikasi | Diterima: sah menurut desain, dampaknya hanya salah tampil di tab penonton |
| G4 | Penonton/host app ≤ 3.7.x | Penanda `bye.gg = "1"` (GU15) wajib dipertahankan codec; app lama → null ("Live tidak bisa dibuka") |
| G5 | Downgrade host | Simpanan tidak ditimpa sampai turnamen baru dimulai |
| G6 | Satu validator | `_isValidGroupKnockout` dipakai `decode` dan `canEncode` (pola temuan #1) |
| G7 | `LastSettings` kunci `groupKnockout` | Tetap ≤ 16 KB; entri tak valid dibuang utuh |

## Group - Playoff (3.10.0 — dari GP-0 dba, review security 2026-11-23)

Bentuk dan aturan baca GR4/GR5/GR8/GR10/GR12/GR18/GR19: `docs/data.md` → Group - Playoff fleksibel. G1–G7 (3.8.0)
tetap berlaku. Verdict: aman dirilis dengan syarat W2. Yang wajib dijaga di kode dan review:

| # | Butir | Penjaga |
|---|---|---|
| W1 | Permukaan decode baru: 3 grup, `wildcards` (tipe salah, satu/tiga id, id kembar, id bukan anggota grup, dua WC segrup, WC = juara/runner-up), QF 3 grup salah susun | GR4, GR18, GR19 → `decode` null; GR18/GR19 diuji sebelum `sources`/`isResolved`/`resolve`; `seedLabel` hanya memakai indeks `wildcards` yang sudah lolos; `wildcards` dibaca di dalam `try` |
| W2 | Satu sumber topologi 3 grup: validator dan `build` berbeda soal tukar/urutan WC → `canEncode` false → simpanan dan live dilewati diam-diam sejak Buat bagan, resume kembali ke sebelum bagan (pola #1) | GR19 tidak mengkodekan ulang aturan: J1–J3 dari `QF1/QF3/QF4.pair1`, R dan grup dari `groups`, WC dari `wildcards`, lalu QF1–QF4 dibandingkan persis dengan keluaran fungsi murni yang sama dengan `build`; test properti 36 kombinasi AC-G26 × `WildcardPick` × ubah format/juara 3: `canEncode` true dan `decode(encode(x)) == x` |
| W3 | `wildcards` ada iff 3 grup dan ada bagan | Mutator menulis/membuang `wildcards` di `state =` yang sama dengan match bagan; `GroupKnockout.copyWith` membawanya (logic.md 21.12 #1) |
| W4 | Jumlah pasangan dari payload | `decodableGroupCounts(P)` = [] untuk P > 16 (tidak ada penulis yang pernah melewatinya), test P = 17 ditolak; jumlah match gugur tetap ≤ 8 (GR12) |
| W5 | Penonton/host app ≤ 3.9.x | 3 grup ditolak lewat GR5 (null, "Live tidak bisa dibuka"); 2×8 dan 4×4 (16 pasangan) tampil benar dengan label lama: diterima. Kode simpanan tetap `PF*`, `bye.gg` tetap "1" |
| W6 | `LastSettings` `groupCount: 3` | 3.10.0: `PF` iff ≥ 3, ≤ 16 KB; 3.9.x membuang entri utuh (default), tanpa crash |
| W7 | Payload live > `MAX_BYTES` (256 KB, `relay/src/index.js:14`) | Kasus dasar 32 pemain < 128 KB (AC-B9). Di atasnya (Fixed 16 pasangan ≥ 3 putaran tambahan, Mixed 32/8 court > ±52 round; 50 round = 248 KB terukur) relay menjawab 413: live berhenti diperbarui, turnamen lokal aman. Lihat #5 |

Catatan untuk review GP-4: cabang G = 3 wajib mewajibkan sisi QF tidak null sendiri (sekarang hanya kalau
`s1 is SeedSource`, `tournament_codec.dart:249`); `groupCount != 4` (`:230`) → `< 3`; cek `_seedPair` slot1 == slot2
(`:258-261`) hanya untuk 2/4 grup; `sources(…, groupCount: 3)` harus total.

| # | Tingkat | Risiko | Tindak lanjut |
|---|---|---|---|
| 5 | Rendah | 413 diperlakukan sebagai "Menunggu internet": coba lagi tiap 30 detik + tiap perubahan (`live_host_controller.dart:146-173`), HP host mengunggah ±256 KB berulang (±30 MB/jam), host diarahkan ke masalah jaringan | Tangani 413 tanpa timer (kirim lagi hanya saat berubah); teks khusus menunggu keputusan host |
| 6 | Info | `MAX_BYTES` bisa dinaikkan: DO berbasis SQLite (`relay/wrangler.toml`), batas nilai 8 MB, bukan 128 KiB | Belum: CPU paket gratis belum diukur, POST anonim jadi lebih efisien untuk penyalahgunaan penyimpanan; jurangnya tetap ada (Tambah round tidak berbatas) |
| 7 | Info (sejak 2.5.0) | Relay membaca seluruh body sebelum mengecek ukuran (`relay/src/index.js:116-118`) | 3.11.0: diganti C6 di bawah (body dibaca lewat stream terbatas di Worker) — CH-1 |

## Co-host (3.11.0 — review security 2026-12-10, keputusan 178)

Spec: `design/spec/logic.md` §22 (22.3 relay, 22.5.3–22.5.4 decode, 22.7a PIN/sesi, 22.8a–22.8b serah, 22.10 S1–S17);
data: `docs/data.md` → Co-host. Verdict: **aman dikodekan dengan syarat C1, C2, C3, C5, C6 masuk spec sebelum kode**
(sudah, 2026-12-10). Kolom Status diperbarui saat rilis (CH-12, 2026-12-22): C1–C7 dikodekan di CH-1 (3499244) dan dijaga
smoke relay SEC-1–SEC-7; C3 di CH-15 (`TournamentLimits`).

| # | Tingkat | Temuan | Penjaga (spec) | Task | Status |
|---|---|---|---|---|---|
| C1 | Tinggi | Worker meneruskan metode apa pun di `/live/:code` ke DO; `POST` DO membuat live dengan `X-Token-Hash` dari klien tanpa `readPayload`. Setelah DO kedaluwarsa, siapa pun yang tahu kode bisa membuat ulang DO: `hostKey` lain → pelepasan palsu (turnamen terhapus dari HP host), atau `X-Token-Hash` berprefiks `hostKey` publik → payload palsu diadopsi ke Hive | I-CH9: daftar rute tetap Worker + DO, DO hanya dibuat di `https://live/create`, header internal hanya di `/create`; `gen` acak per DO, dicek sebelum adopsi/pelepasan (22.5.1, 22.8a) | CH-1, CH-2, CH-5, CH-6 | selesai |
| C2 | Tinggi | `load()` → `await` digest/`request.text()` → `save()` membuka input gate DO: dua `PUT If-Match` sama → dua 200 (satu tulisan hilang); R7 ‖ R10 menghidupkan co-host yang dicabut; R6/R7 ‖ R13 menurunkan `fails`/menghapus `dead` | I-CH8: semua kerja non-storage sebelum `storage.get`, lalu get → cek → satu `put` tanpa `await` lain, di **semua** handler | CH-1 (SEC-2) | selesai |
| C3 | Sedang | Codec tanpa batas jumlah pemain/court/match per round/panjang nama/booking: tulisan co-host ±256 KB → Hive host → berat/beku tiap boot | 22.5.4: batas = "rusak" di `decode` + `canEncode`, satu validator (pola G6/W2); keputusan 169 tetap | CH-0b, CH-15 (SEC-3) | selesai |
| C4 | Rendah | `tokenHash` R17 pilihan klien bisa berprefiks `hostKey` lama → host lama tidak melepas, dua HP host | R17: `^[0-9a-f]{64}$` + prefiks ≠ `hostKey` → 400 | CH-1 (SEC-4) | selesai |
| C5 | Rendah | R1/R2 tidak menulis `hostApp`/`tid`, padahal R7 membandingkannya | R2 menulis seperti R5; R7 `409 tournament` kalau tidak ada | CH-1 (SEC-5) | selesai |
| C6 | Rendah | Tolak lewat `Content-Length` hanya kalau header ada; chunked tetap dibaca penuh | Worker `readBody`: `Content-Length` > batas → 413; selain itu stream dibaca dengan batas → 413 begitu lewat (256 KB / 512 byte). Opsi `411` tidak dipilih: HTTP/2 tidak mewajibkan header, host 3.10 tidak boleh ditolak | CH-1 (SEC-6) | selesai |
| C7 | Rendah | Jawaban berisi `T` + PIN, sesi `S`, dan amplop bisa di-cache | `Cache-Control: no-store` (R1, R2, R9, R13, amplop); `If-Match` di `Allow-Headers` | CH-1 (SEC-7) | selesai |

**Risiko diterima** (tidak menahan rilis 3.11.0):

| # | Tingkat | Risiko | Alasan / batas |
|---|---|---|---|
| C8 | Rendah | `sessionStorage` dipulihkan browser atau tab diduplikat membawa sesi co-host (S8) | Keputusan 178 (1): sesi berumur 24 jam di relay (`sess` = `{h, exp}`) |
| C9 | Info | Koreksi S7: storage DO hanya memegang `SHA-256(T)`, jadi PIN tidak bisa ditebak offline tanpa `T` | Perbandingan `crypto.subtle.timingSafeEqual`; PIN tanpa bias (Uint16, tolak ≥ 60.000) sudah benar |
| C10 | Info | Amplop publik bertambah (`dead`, `ready`, `app`, `active`, `hostKey`, `handover.slot`, `handed`, `declined`, `gen`): penonton bisa melihat versi app co-host dan bendera turnamen berjalan (S10) | Tanpa nama/rahasia; menghindari permintaan bertoken saat dialog serah |
| C11 | Info | Token co-host di fragment tidak terkirim ke server/`Referer`, tapi tersimpan di riwayat browser + sinkronisasi riwayat | PIN menutup (tanpa PIN tidak bisa menulis). Origin `asepsugi.github.io` dipakai bersama semua proyek Pages host: skrip di repo Pages lain bisa membaca IndexedDB app (sejak 2.5.0) → **jangan taruh konten tak tepercaya di origin itu** |
| C12 | Rendah | Pemegang link yang sengaja salah PIN 5 kali mematikan link beserta sesi co-host aktif (DoS satu slot) | Keputusan 178 (2): host Cabut → Undang |
| C13 | Rendah | Co-host yang ditunjuk bisa mengklaim dengan hash tanpa preimage → live tanpa host sampai TTL 3 hari | Penerima dipilih host. Dampak: HP host lama sudah melepas turnamen; tidak ada yang bisa mengundang/mencabut sampai TTL; salinan tetap di relay dan HP penerima. Diterima |
| C14 | Rendah | Host baru di `SFSafariViewController` (iOS, UA sama dengan Safari) tidak terdeteksi sebagai browser dalam-app → tanpa "Buka di browser"; wadahnya terpisah dari Safari | Belum diverifikasi (CH-17); logic.md 22.11 Q-5 |
| C15 | Rendah | S16: token host `H` di URL `intent://…#/host/KODE-H` diserahkan ke OS dan tersimpan di riwayat Chrome (+ sinkronisasi akun; `location.replace` hanya menghapus back-stack). Tanpa PIN, berlaku selama live hidup | Dibuat hanya saat tombol diketuk, tidak ditampilkan/di-log/disimpan, fragment tidak terkirim ke server, `replace` segera (review CH-16 2026-12-22) |
| C16 | Info | App pemilik WebView (Instagram) melihat URL `intent://` berisi `H`; intent tanpa `package=` jatuh ke browser bawaan, Android ≤ 11 bisa menampilkan pemilih app | Bukan eksposur baru: app itu sudah bisa membaca simpanan WebView |
| C17 | Rendah | S16-a: link `#/host/` buatan pihak lain langsung menulis Hive tanpa konfirmasi (turnamen terakhir tergeser, sesi live tertimpa). `hostKey` 8 hex = cek konsistensi, bukan autentikasi | Keputusan 181: diterima; dampak hanya di HP pembuka, relay memeriksa SHA-256 penuh. Dialog konfirmasi boleh menyusul (PATCH) |
| C18 | Rendah | S16-b: WebView yang tidak menangani `intent://` menampilkan halaman galat berisi URL + `H` | Keputusan 180: tombol hanya untuk app yang terbukti di uji HP (Instagram); perbaikan kode menyusul (CH-16b) |

WebView asal dan browser luar sama-sama host dengan token yang sama (keputusan 178 (3)/179), dilindungi `If-Match`.


### Dependensi `qr` (syarat vetting)

Publisher terverifikasi `kevmoo.com`, repo `github.com/kevmoo/qr.dart`, dependensi hanya `meta`, Dart murni (bukan
plugin, tanpa native). Syarat sebelum merge CH-8:

- Versi dipatok **persis** tanpa `^`: `qr: 4.0.1` (butuh Dart ^3.13.0; toolchain lokal Dart 3.13.3 dan CI Flutter
  3.47.4 memenuhi, `environment.sdk` di `pubspec.yaml` tidak diubah). Kalau `flutter pub get` gagal → `qr: 3.0.3`.
- sha256 dari `pubspec.lock` (4.0.1): `f9461594b257c2ec882159fb8100db28408f6aacdba5b21f109708bce2e482b6`.
- `grep -rE "dart:io|dart:ffi|dart:js|package:http|Process"` atas `lib/` paket di pub-cache: kosong (bukti di laporan
  CH-8).
- Naik versi berikutnya = vetting ulang.

### Dependensi `crypto` (CH-2, 2026-12-13)

SHA-256 untuk `hostKey`, `tokenHash` R17, dan FakeRelay memakai `package:crypto` (dart-lang), bukan tulisan tangan:
salah hash di web = host melepas turnamennya sendiri atau klaim terkunci. Paket sudah ada di graf runtime lewat `hive`
dan `uuid` (tanpa kode/pemasok baru); kini dependensi langsung yang dipatok **persis** `crypto: 3.0.7`, sha256
`pubspec.lock` `c8ea0233063ba03258fbcf2ca4d6dadfefe14f02fab57702265467a19f27fadf`. Vektor test 64 hex dari
`shasum -a 256` di `test/services/live_relay_test.dart`. Naik versi = vetting ulang.

