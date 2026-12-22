# Data — persistensi lokal

Pemilik: dba. Baca kalau mengubah bentuk simpanan, `services/storage/`, resume, Lanjutkan turnamen, atau slot
`active`/`lastFinished`. Produk: `PRD.md` §5.10. Seluruh MVP PRD sudah jalan, termasuk bagian 5 (Penyimpanan Data).

## Codec & store

- `services/storage/tournament_codec.dart` — `ActiveTournament` ↔ JSON, Dart murni, ter-test. Sengaja **bukan**
  TypeAdapter Hive: model domain jadi bebas anotasi/codegen dan tidak perlu mengelola nomor `typeId`.
- `schemaVersion` dinaikkan kalau bentuk JSON berubah tidak kompatibel (sekarang 2 = app v2), dan tiap simpanan
  membawa `appVersion` (`lib/core/app_version.dart`, harus sama dengan `version` di pubspec — dijaga test; tidak
  tampil di Beranda v2; tampil lagi di 3.2.0, keputusan 20).
- Simpanan app lama (skema 1, tanpa `appVersion`, skor per set) sengaja tidak dimuat: turnamen dari app lama tidak
  dimuat di app v2 (keputusan host 2026-10-22), format per set sudah dihapus dari kode. Payload beda versi atau rusak
  (app di-kill di tengah tulis) di-`decode` jadi `null`, bukan melempar — turnamennya saja yang hilang, app tetap bisa
  dibuka.
- Kunci simpanan opsional (simpanan lama tetap terbaca) dan kunci lama yang diabaikan ditulis bersama aturannya di
  `docs/architecture.md` (cari "kunci simpanan").
- `services/storage/tournament_store.dart` — box Hive `tournament` berisi 3 key: `active`, `lastFinished`, dan `live`
  (sesi live score, `docs/live.md`). `TournamentStore.memory()` dipakai test dan sebagai penyelamat kalau box gagal
  dibuka (disk penuh, browser mode private).

## Riwayat bentuk simpanan

Semua rilis memakai `schemaVersion` 2 sejak 2.0.0; yang bertambah hanya kunci opsional, jadi simpanan lama tetap terbaca
tanpa migrasi. Fixture literal tiap bentuk ada di test (SP-1 menambahkan yang belum ada, lihat "Test wajib").

| Bentuk | Sejak | Kunci | Perlakuan decoder sekarang |
|---|---|---|---|
| skema 1 (skor per set, tanpa `appVersion`) | app lama | — | ditolak (null), keputusan host 2026-10-22 |
| skema 2 | 2.0.0 | `schema`, `appVersion`, `tournament`, `bye`, `resting` | dasar |
| `startMinute` di court | 2.2.0 | opsional | tanpa kunci = 0 |
| `name` di config | 2.3.0 | opsional | tanpa kunci = tanpa nama |
| `withdrawn` | 2.x (Kelola pemain) | opsional | tanpa kunci = kosong |
| `credits` | sampai 2.6 | — | dibuang, tidak dibaca |
| `extraPutaran` | 3.1.0 | opsional | tanpa kunci = 0 |
| sparing: `config.clubs`, `players[].club`, `restingPairs`, penanda di `bye` | 3.2.0 | opsional, satu paket | tanpa `config.clubs` = turnamen biasa (lihat di bawah) |
| `mode: "mexicano"` | 3.4.0 | nilai baru, tanpa kunci baru | ditolak kalau bersama `clubs` atau bukan Americano (lihat "Mexicano"); pembaca ≤ 3.3.x menolaknya (null) |
| `settings.<olahraga>` (pengaturan terakhir) | 3.4.0 | kunci Hive terpisah, bukan bagian payload turnamen | tak terbaca = default; ≤ 3.3.x tidak membacanya |
| tukar pemain | 3.5.0 | tanpa kunci baru | `resting[n]` round terakhir bisa berubah oleh tukar dan boleh berisi pemain yang dikeluarkan; codec tidak berubah, 3.4.x membacanya apa adanya (`logic.md` §15.1) |
| Grup + Gugur: `config.groupKnockout`, `matches[].phase`, sisi gugur belum diketahui = `null`, penanda `bye.gg` | 3.8.0 | opsional, satu paket | tanpa `config.groupKnockout` = round-robin (semua simpanan ≤ 3.7.x); satu paket utuh atau payload rusak (lihat "Grup + Gugur"); pembaca ≤ 3.7.x menolaknya (null) lewat `bye.gg` |
| `settings.<olahraga>.groupKnockout` | 3.8.0 | kunci opsional di JSON `v` 1 | tanpa kunci = round-robin; ≤ 3.7.x mengabaikannya (membaca sebagai Fixed biasa) |
| Group - Playoff fleksibel: `groups.length` 3, `formats.PF` iff G ≥ 3, `groupKnockout.wildcards`, batas 32 pemain | 3.10.0 | opsional (`wildcards`) + rentang nilai baru | 2 dan 4 grup byte-sama dengan 3.9.x; 3 grup = G ∈ `decodableGroupCounts` + `wildcards` (lihat "Group - Playoff fleksibel"); pembaca ≤ 3.9.x menolak 3 grup (null) lewat GR5 |
| `settings.<olahraga>.groupKnockout.groupCount` 3 | 3.10.0 | nilai baru di JSON `v` 1 | `groupCount` 2, 3, 4; pembaca ≤ 3.9.x membuang seluruh entri (default) |
| Co-host: `live.coHosts`/`takeover`/`claim`/`gen`, kunci Hive `liveTrash` dan `claimUndo` | 3.11.0 | kunci opsional di JSON `live` + kunci Hive baru; payload turnamen **tidak berubah** | tanpa kunci = nilai bawaan; ≤ 3.10 mengabaikannya (lihat "Co-host (3.11.0)") |

## Sparing (3.2.0, MINOR)

Keputusan host: `schemaVersion` tetap 2, simpanan 3.1.0 terbaca sebagai turnamen biasa apa adanya (AC-S19). Aturan
produknya: PRD §13, `design/spec/logic.md` §13. Di sini hanya bentuk simpanannya. Semua kunci baru opsional dan ditulis
**hanya** untuk turnamen sparing: encode turnamen biasa menghasilkan byte yang sama dengan 3.1.0 (test lama tidak berubah).

### Bentuk

```json
{ "schema": 2, "appVersion": "3.2.0",
  "tournament": { "id": "...", "createdAt": "...", "isFinished": false,
    "config": { "sport": "padel", "mode": "fixed", "...": "...",
      "clubs": [ {"id": "club-1", "name": "PB Garuda"}, {"id": "club-2", "name": "Matcha Club"} ],
      "players": [ {"id": "p1", "name": "Andi", "club": "club-1"}, "..." ],
      "fixedPairs": [ "..." ] },
    "matches": [ "..." ] },
  "bye": { "sparing": "1" },
  "resting": { },
  "restingPairs": { "1": ["pair-g3", "pair-g4", "pair-m3"] },
  "withdrawn": [ ],
  "extraPutaran": 0 }
```

- **`config.clubs`**: daftar tepat dua `{id, name}`; urutan = klub pertama (blok atas layar Pemain), klub kedua. Id string
  tak kosong dan berbeda (SP-8 memberi `club-1`/`club-2`; decoder hanya menuntut berbeda), nama string tak kosong.
  Batas 20 huruf dan keunikan tidak peka huruf besar adalah aturan layar Pemain, **tidak** diperiksa saat membaca
  (membaca tidak menolak data yang masih bisa ditampilkan). Tidak ditulis untuk turnamen biasa; `isSparing` =
  `clubs != null`. Klub tidak berubah selama turnamen: tidak ada migrasi klub, tidak ada hapus klub.
- **`players[].club`**: id klub, ditulis di **setiap** pemain turnamen sparing: asli, pengganti dari Atur pasangan, baru
  dari Kelola pemain, dan yang sudah keluar (tetap di `config.players`, tetap membawa klubnya). Pemain tidak pernah
  pindah klub (K8): kunci ini tidak pernah ditulis ulang dengan nilai lain. Pemain turnamen biasa tidak punya kunci ini.
- **`restingPairs`**: `{"<round>": ["<pairId>", ...]}`, semua pasangan yang tidak main di round itu (klub pertama dulu).
  Hanya Fixed sparing, karena Fixed sparing bisa mengistirahatkan beberapa pasangan per round; `bye` (satu pasangan
  per round) tetap milik Fixed biasa dan di sparing tidak berisi nomor round. Ditulis hanya kalau tidak kosong.
  Mixed sparing tidak memakainya: istirahatnya tetap `resting` (id pemain), klubnya dari `players[].club`.
- **`extraPutaran`** dipakai ulang tanpa kunci baru: di Fixed sparing artinya **jumlah satuan** (blok `L` match,
  `logic.md` §13.3) yang sudah dibuat, `u` di rumus blok `K = g + u`; di Fixed biasa tetap jumlah putaran. Tafsir ikut
  `isSparing`, jadi tidak ambigu. Di sparing nilainya ≥ 0; Mixed sparing selalu 0. Tetap naik walau Atur pasangan mengubah
  jumlah pasangan (`g`, `L` dihitung ulang dari jumlah baru).
- **Encode menolak bentuk yang tidak terbaca** (review SP-1, PATCH 3.3.2): `TournamentCodec.canEncode` memakai aturan baca
  yang sama (bentuk sparing, `roundNumber` 1..`maxRoundNumber` = 1000). `encode` melempar `UnreadableTournamentError`
  juga di rilis; `TournamentStore` melewati tulisan (simpanan sah terakhir tetap, `archiveActive` tidak mengosongkan slot
  aktif) dan live tidak mengirim (penonton tetap di kiriman sah terakhir). Jaring test: `assert(canEncode)` di auto-save
  `TournamentController`, jadi mutator yang merusak bentuk gagal di test, bukan baru ketahuan saat resume.
- **Penanda di `bye`**: payload sparing menulis `"bye": {"sparing": "1"}` (tambahan atas nomor round, yang kosong).
  Ini sengaja: decoder 3.1.0 melakukan `int.parse` pada tiap kunci `bye`, jadi kunci "sparing" membuatnya melempar dan
  `decode` jadi null di app lama (lihat "Risiko app lama"). Decoder 3.2.0 membuang kunci persis `sparing` sebelum
  membaca nomor round; kunci non-angka lain tetap membuat payload rusak. Nilai "1" = revisi bentuk sparing; nilai lain
  → null (revisi sparing berikutnya yang tidak kompatibel menaikkannya dan app lama menolak dengan cara yang sama).

### Aturan baca (satu fungsi decode, Dart murni; semua pelanggaran = `decode` mengembalikan null, bukan melempar)

Pembaca membedakan dua keadaan: **turnamen biasa** (tidak ada `config.clubs`) dan **sparing** (ada). Kunci sparing
di salah satu keadaan yang salah berarti payload rusak, karena tidak ada penulis yang bisa menghasilkannya.

| Kondisi | Hasil |
|---|---|
| Tanpa `config.clubs`, tanpa `club` di pemain, tanpa `restingPairs`, `bye` tanpa "sparing" | turnamen biasa (semua simpanan ≤ 3.1.0, dan turnamen biasa 3.2.0) |
| Tanpa `config.clubs` tapi ada `club` di pemain, `restingPairs`, atau `bye.sparing` | null |
| `clubs` bukan list tepat 2, elemen bukan `{id: String, name: String}`, id kosong/sama, nama kosong | null |
| `bye.sparing` tidak ada atau bukan "1" padahal ada `clubs` | null |
| Ada pemain di `config.players` tanpa `club`, atau `club` bukan salah satu id klub | null |
| `fixedPairs` / `pair1` / `pair2` di match: anggota tidak ada di `config.players`, atau dua anggota beda klub | null |
| Match: `pair1` bukan klub pertama atau `pair2` bukan klub kedua (invarian S4) | null |
| `restingPairs` bukan `{angka: [String]}` | null |
| `extraPutaran` bukan int (turnamen biasa maupun sparing, sama dengan 3.1.0) | null |
| `extraPutaran` negatif, hanya kalau ada `config.clubs` (turnamen biasa tetap menerimanya seperti 3.1.0, AC-S19) | null |
| `extraPutaran`, `withdrawn`, `resting` untuk turnamen biasa | seperti sekarang |
| `bye` bernomor round di payload sparing | diterima apa adanya: sparing memang tidak menulisnya, tapi itu keadaan data, bukan bentuk yang ditolak |

Alasan memeriksa S2 dan S4 saat baca: layar sparing menurunkan klub pasangan dari klub anggotanya dan menaruh `pair1` di
atas tanpa penjagaan sendiri; payload yang melanggarnya akan membuat widget melempar, sedangkan kontraknya "membaca data
rusak tidak pernah merusak app". Yang **tidak** diperiksa: id pasangan di `restingPairs` yang tidak ketemu, jumlah pemain
aktif per klub, jumlah pasangan per klub. Itu keadaan, bukan bentuk; helper klub di model (SP-1) harus **total** (id tak
dikenal → dilewati / null, tidak pernah melempar).

Penulisan: `encode(decode(x)) == x` untuk payload sparing yang sah (urutan kunci tetap, `clubs` setelah `name`, `club`
setelah `name` pemain). Kunci opsional sparing tidak ditulis kalau kosong/tidak berlaku.

### Risiko app lama dan mitigasinya

Simpanan sparing ada di dua tempat: Hive di device host (`active`, `lastFinished`) dan salinan di relay live, yang
dibaca penonton lewat `TournamentCodec.decode` yang sama. App 3.1.0 yang masih ter-cache di PWA (versi baru baru aktif di
reload ke-2, `docs/infra.md`) tanpa penjagaan akan **membaca payload sparing sebagai turnamen biasa**: kunci baru
diabaikan.

| Pembaca | Tanpa penanda | Dengan penanda `bye.sparing` (disetujui host 2026-11-08, PRD K13) |
|---|---|---|
| Penonton web 3.1.0 buka link live sparing | Jadwal tanpa Istirahat per klub, Klasemen satu tabel campur dua klub, tanpa skor klub; kelihatan benar tapi salah | `decode` null → layar "Live tidak bisa dibuka" (`LiveViewStatus.unreadable`, sudah ada di 3.1.0). Pembukaan berikutnya memuat 3.2.0 |
| Host dengan tab/instalasi 3.1.0 tersisa membaca `active` sparing di box yang sama | Turnamen terbuka sebagai biasa; skor yang diinput disimpan ulang **tanpa** klub (klub hilang permanen); Tambah round Fixed membuat pasangan sesama klub; Buat R Mixed mencampur klub | null → Beranda kosong, **simpanan tidak ditimpa** sampai host memulai turnamen baru; app 3.2.0 membacanya lagi |

Jalur host jarang terjadi (Hive per origin, app native tidak bisa di-downgrade tanpa uninstall yang menghapus data),
penonton yang baru sekali membuka sebelum update adalah jalur yang realistis. Tidak ada jalan membuat app 3.1.0 yang sudah
terpasang memahami sparing; menolak dengan layar yang sudah ada adalah pilihan paling aman yang bisa dibuat dari sisi 3.2.0.
Konsekuensi yang diterima: selama versi lama masih aktif di HP penonton, ia melihat "Live tidak bisa dibuka" untuk live
sparing (bukan data salah), dan perlu membuka link sekali lagi setelah update tertarik. Relay tidak diubah (hanya
memeriksa `schema` angka + `tournament` objek), jadi tidak ada deploy relay.

Penanda ini harus dipertahankan oleh siapa pun yang menyentuh codec: menghapusnya menghidupkan kembali baris "Tanpa
penanda". Kalau suatu hari app 3.1.0 sudah tidak mungkin beredar, penanda tetap berguna sebagai revisi bentuk sparing.

### Test wajib (SP-1)

`test/services/sparing_codec_test.dart` (nama test memakai ID AC):
- AC-S19 simpanan 3.1.0: fixture literal JSON (Fixed dengan `extraPutaran`, Mixed dengan `withdrawn`, skema 2 minimal
  tanpa `name`/`startMinute`/`extraPutaran`) terbaca sebagai turnamen biasa (`isSparing` false, `clubId` null semua); encode
  turnamen biasa tidak memuat kunci `clubs`, `club`, `restingPairs`, `sparing`.
- AC-S20 round trip: 13A setelah R3 + R6 diakhiri (istirahat per round, `extraPutaran`), Mixed sparing dengan pemain keluar
  dan pemain baru berklub, pemain pengganti Atur pasangan (Gilang, Oki); `encode(decode(x)) == x`.
- Rusak → null untuk tiap baris tabel aturan baca (satu test per baris), termasuk payload terpotong.
- Penanda: JSON sparing berisi `bye` dengan kunci yang tidak bisa di-`int.parse` (menjaga perilaku yang dibutuhkan decoder
  3.1.0); decoder 3.2.0 membacanya tanpa menjadikannya nomor round.
- Ukuran: 7/8 pasangan (30 pemain, terbesar per satuan: 56 match) + 2 satuan tambahan, encode < 256 KB (`MAX_BYTES`
  relay). Perkiraan ±660 B per match (id pemain UUID) = ±37 KB per satuan, jadi masih jauh; tulis angka sebenarnya di
  komentar test.

## Mexicano (3.4.0, MINOR)

Keputusan host: `schemaVersion` tetap 2 (PRD §14, keputusan 23–41). Aturan produk: PRD §14, `design/spec/logic.md` §14. Di sini
hanya bentuk simpanannya. Perubahan payload turnamen cuma satu nilai: `config.mode = "mexicano"` (`c.mode.name`,
`tournament_codec.dart:143`). Tidak ada kunci baru; Fixed, Mixed, dan Sparing ter-encode byte-sama dengan 3.3.x (MX-1
membuktikannya dengan fixture literal). Turunan Mexicano mengikuti Mixed: istirahat di `resting` (id pemain), `bye` kosong,
tanpa `restingPairs`, `extraPutaran` 0, `withdrawn` terpakai (Kembalikan, keputusan 39).

### Kenapa `schemaVersion` tetap 2 dan tanpa penanda

Pembaca ≤ 3.3.x menolak `mode: "mexicano"` sendiri. Menaikkan skema (selalu MAJOR) akan membuang simpanan 3.3.x di app baru,
dan penanda seperti `bye.sparing` tidak perlu:

- `_readConfig` memakai `PartnerMode.values.byName(j['mode'] as String)` (`tournament_codec.dart:200`). Baris yang sama ada di
  semua rilis: bc38717:111, 3.1.0 (10817f4):122, 3.2.0 (564ea67):186, 3.3.2 (8af509b, `main`). Enum lama hanya
  `{fixed, mixed}`, jadi `byName("mexicano")` melempar `ArgumentError`.
- Pelemparnya di dalam `try { … } catch (_) { return null; }` (`tournament_codec.dart:68`, `106-110`): `decode` null. `schema` 2 dan
  `appVersion` String lolos dulu (`:70`), jadi penolakan memang karena `mode`.
- Penonton ≤ 3.3.x: `_check` menerima `null` dari `decode` sebagai `LiveViewStatus.unreadable`
  (`features/live/live_view_controller.dart:83-85`) → layar "Live tidak bisa dibuka"; pembukaan berikutnya memuat versi baru.
  Relay tidak berubah: hanya memeriksa `schema` angka dan `tournament` objek (`relay/src/*.js:121`), tidak membaca `mode`.
- Host ≤ 3.3.x (tab/instalasi tersisa di box yang sama): `loadActive` → null (`tournament_store.dart:42`), `build()` mengembalikan
  null, dan listener auto-save mengabaikan state null (`tournament_controller.dart:34`), jadi tidak ada tulisan yang menimpa
  `active`. Simpanan tertimpa **hanya** kalau host memulai turnamen baru di versi lama (risiko yang sama dengan Sparing, "Risiko
  app lama"). `lastFinished` Mexicano di versi lama juga null (kartu terakhir tidak muncul) tetapi tidak dihapus.
- Konsekuensi yang diterima, sama dengan Sparing: selama versi lama masih aktif, live Mexicano terlihat "tidak bisa dibuka",
  bukan data salah. Ini dibuktikan dengan membaca kode (versi lama tidak bisa dijalankan di sini); MX-1 menguji decoder
  menolak `mode` tak dikenal (`mode: "zzz"` → null), perilaku yang sama dengan yang dipakai versi lama.

### Aturan baca baru (semua = `decode` null, bukan melempar)

| Kondisi | Hasil |
|---|---|
| `mode` = `"mexicano"` dan ada `config.clubs` | null (Mexicano tanpa klub; kartu Mexicano tidak ada di Sparing, AC-M2) |
| `mode` = `"mexicano"` dan `scoring` ≠ `"americano"` | null (Mexicano selalu Americano, `ScoreFormat.forMexicano`) |
| `mode` = `"mexicano"` dengan kunci sparing lain (`club` di pemain, `restingPairs`, `bye.sparing`) | null lewat aturan yang sudah ada (tanpa `clubs`, kunci sparing = rusak) |
| `mode` bukan `fixed`, `mixed`, atau `mexicano` | null (`byName` melempar, ditangkap) |

`canEncode` ikut dua aturan pertama supaya `encode` melempar `UnreadableTournamentError` dan store melewati tulisannya, sama
seperti bentuk sparing yang rusak. Alasan memeriksa saat baca: layar Mexicano tidak punya cabang klub dan memakai Total Point;
payload yang melanggarnya tidak bisa ditulis penulis mana pun. Yang **tidak** diperiksa: jumlah pemain dan kehadiran per round
(keadaan, bukan bentuk; `canReinstate` harus total).

### Pengaturan terakhir (`settings.<olahraga>`)

Pengaturan Konfigurasi turnamen terakhir, supaya turnamen berikutnya tidak mengisi ulang court dan format (keputusan 33–38).
Kode: `services/storage/last_settings.dart` (KF-1), Dart murni, ter-test.

- **Kunci**: `settings.tennis` dan `settings.padel` (`SportType.name`) di box Hive `tournament`, bernilai String JSON seperti
  `active`/`lastFinished`/`live`. Dibaca dan ditulis lewat `TournamentStore` (`_read`/`_write`), jadi `TournamentStore.memory()`
  ikut berlaku. Di luar `TournamentCodec`: tanpa `schema`/`appVersion`, tidak pernah ikut payload turnamen atau relay, tidak
  disentuh `archiveActive`.
- **Bentuk**:

```json
{ "v": 1, "mode": "mexicano", "scoring": "americano", "target": 24, "duration": 15,
  "courts": [ {"name": null, "colorIndex": 0, "bookingMinutes": 120},
              {"name": "Court Timur", "colorIndex": 1, "bookingMinutes": 120} ] }
```

- **Validasi per field**. Satu pelanggaran = **seluruh entri** tak terbaca (tanpa perbaikan sebagian, supaya layar tidak terisi
  setengah rusak):

| Field | Syarat |
|---|---|
| `v` | int tepat 1 (nilai lain, termasuk versi lebih baru, = tak terbaca) |
| `mode` | nama enum `fixed`/`mixed`/`mexicano` |
| `scoring` + `target` | `scoring` nama `ScoringMethod`; `target` int dengan `ScoreFormat.isValid` (Race to 2–9, Best of 1–15, Americano 2–99); `mode` mexicano wajib `americano` (sama dengan aturan baca turnamen) |
| `duration` | int kelipatan 5 (`TournamentConfig.durationStep`) dalam 5–180 (`_maxDuration`, `konfigurasi_screen.dart:38`) |
| `courts` | list 1..`TournamentConfig.maxCourts` (10) map |
| `courts[].colorIndex` | int 0..`MabarColors.courtPalette.length - 1` (`mabar_theme.dart:64`, sekarang 0–9) |
| `courts[].bookingMinutes` | int kelipatan 60 dalam 60–720 (stepper 1–12 jam, `konfigurasi_screen.dart:283-285`) |
| `courts[].name` | null atau String; String kosong/spasi saja dibaca null. Panjang tidak diperiksa (UI tidak membatasinya) |
| Panjang String JSON | maksimal 16 KB; lebih dari itu tak terbaca (jaring untuk data rusak/raksasa) |

- **Nama court**: ditulis `null` kalau sama dengan label default "Court n" (n = urutan). Konfigurasi menulis nama default ke
  config saat kolom kosong (`_CourtDraft.label`, `konfigurasi_screen.dart:333-336`), jadi yang dibandingkan label default,
  bukan string kosong. Tanpa ini, mengubah jumlah court di turnamen berikutnya membawa "Court 3" yang salah urutan. Id court
  tidak disimpan: tiap Konfigurasi dibuka court mendapat id baru (`Uuid().v4()`, `:65`).
- **Kapan ditulis**: sekali per turnamen **baru**, di `startIfNeeded` setelah `state` dibuat (bukan di cabang `identical` yang
  kembali lebih awal, `tournament_controller.dart:48`). Resume, Lanjutkan turnamen, dan Kelola court tidak menulis. Termasuk
  turnamen Sparing (modenya fixed/mixed, tanpa klub). Tidak ikut: nama turnamen, pemain, klub, pasangan. Tulis ulang menimpa
  seluruh entri olahraga itu (satu `put` per kunci); olahraga lain tidak disentuh. Kegagalan tulis (disk penuh) ditelan:
  turnamen tetap jalan, hanya pengaturan tidak tersimpan. Satu panggilan di satu tempat dan tidak ada mutator yang menulisnya,
  jadi tidak ada call site yang bisa lupa atau menggandakan; ini juga bukan state turnamen, jadi jalur auto-save turnamen tetap satu.
- **Perlakuan tak terbaca**: kunci tidak ada, bukan JSON, bukan map, atau melanggar satu baris tabel → `LastSettings.read`
  mengembalikan null tanpa melempar (`try/catch` di sekitar `jsonDecode` dan cast, pola `TournamentCodec.decode`). Konfigurasi
  memakai default 03a (Fixed, Race to 6, durasi bawaan olahraga, 2 court × 2 jam). Entri rusak tidak dihapus atau diperbaiki;
  ditimpa pada turnamen berikutnya.
- **Turunan saat dibaca**: Sparing + entri Mexicano → mode Mixed, format dan court tetap (`LastSettings.forSparing`): penyesuaian
  di layar, bukan perubahan simpanan.
- **Versi lama**: ≤ 3.3.x tidak membaca kunci ini. Akses ke box hanya lewat `TournamentStore` dengan kunci tetap (`active`,
  `lastFinished`, `live`); tidak ada yang menghitung atau mengosongkan isi box (`.keys`/`.clear` tidak muncul di
  `lib/services` dan `main.dart`), jadi kunci tambahan diabaikan dan entri 3.4.0 tetap utuh. Bentuk berikutnya yang tidak
  kompatibel menaikkan `v`; pembaca lama menganggapnya tak terbaca (default).

### Test wajib

- MX-1 `test/services/mexicano_codec_test.dart` (AC-M20): fixture literal 3.3.x Fixed/Mixed/Sparing terbaca dan ter-encode
  byte-sama; round trip Mexicano dengan pemain keluar; tiap baris tabel aturan baca → null; `mode: "zzz"` → null.
- KF-1 `test/services/last_settings_test.dart`: satu test per baris tabel validasi (→ null, tidak melempar), JSON terpotong,
  `v: 2`, round trip (nama default → null → "Court n"), tennis dan padel terpisah, Sparing + Mexicano → Mixed, nama turnamen
  tidak tersimpan, resume tidak menulis, olahraga lain tidak berubah.

## Grup + Gugur (3.8.0, MINOR)

**Final (dba, GG-0, 2026-11-17).** `schemaVersion` tetap 2: semua kunci baru opsional dan hanya ditulis untuk turnamen Grup +
Gugur, jadi encode round-robin, Mixed, Mexicano, dan Sparing byte-sama dengan 3.7.x (AC-G16) dan simpanan 3.7.x terbaca tanpa
migrasi. Tidak ada bentuk yang memaksa kenaikan skema, jadi tidak ada keputusan MAJOR untuk host. Aturan produk: PRD §16,
`design/spec/logic.md` §18. Di sini hanya bentuk simpanan dan aturan baca.

### Bentuk

```json
{ "schema": 2, "appVersion": "3.8.0",
  "tournament": { "id": "...", "createdAt": "...", "isFinished": false,
    "config": { "sport": "padel", "mode": "fixed", "scoring": "raceTo", "target": 6, "...": "...",
      "fixedPairs": [ {"id": "pair-1", "player1Id": "p1", "player2Id": "p2"}, "..." ],
      "groupKnockout": {
        "groups": [ ["pair-1", "pair-3", "pair-5", "pair-7"], ["pair-2", "pair-4", "pair-6", "pair-8"] ],
        "formats": { "SF": {"scoring": "raceTo", "target": 6}, "J3": {"scoring": "raceTo", "target": 4},
                     "F": {"scoring": "raceTo", "target": 9} },
        "thirdPlace": true } },
    "matches": [
      { "id": "m-r1-1", "roundNumber": 1, "...": "...", "pair1": {"id": "pair-1", "...": "..."}, "phase": "A" },
      { "id": "m-r7-1", "roundNumber": 7, "...": "...", "pair1": {"id": "pair-1", "...": "..."}, "phase": "SF1" },
      { "id": "m-r8-1", "roundNumber": 8, "...": "...", "pair1": null, "pair2": null, "phase": "F" } ] },
  "bye": { "gg": "1" }, "resting": { }, "withdrawn": [ ], "extraPutaran": 0 }
```

- **`config.groupKnockout`** (ditulis hanya kalau `config.groupKnockout != null`; letaknya sesudah `fixedPairs`).
  - `groups`: list 2 atau 4 elemen (Grup A..D menurut indeks), tiap elemen list id pasangan (`fixedPairs[].id`) **urut
    round-robin** (urutan masuk di layar Grup, `logic.md` §18.1). `groupCount` **tidak** disimpan: = `groups.length`.
    Model boleh punya `groups` kosong selama Konfigurasi/layar Grup; turnamen yang disimpan selalu sesudah layar Grup, jadi
    `groups` selalu terisi saat `ActiveTournament` pertama dibuat (GG-4 menjaganya; `canEncode` menolak sisanya).
  - `formats`: peta kode babak → `{scoring, target}` (nama kunci sama dengan `config.scoring`/`target`). Kode = awalan
    `MatchPhase.code`: `PF` (perempat final, **hanya** kalau 4 grup), `SF`, `J3`, `F`. `J3` selalu ada walau `thirdPlace`
    false (format terakhir tetap diingat, keputusan 100). Urutan tulis = urutan enum `KnockoutRound` (PF, SF, J3, F).
    Format fase grup tetap `config.scoring`/`target`, tidak disalin.
  - `thirdPlace`: bool.
- **`matches[].phase`**: string `MatchPhase.code` ('A'..'D', 'PF1'..'PF4', 'SF1', 'SF2', 'F', 'J3'), ditulis hanya kalau
  `phase != null`, sesudah `woReason`. Di turnamen Grup + Gugur **setiap** match punya `phase`.
- **Sisi belum diketahui** (`Pair.tbd`, "Pemenang SF1"): `pair1`/`pair2` ditulis `null` (bukan objek berid kosong, supaya
  tidak tertukar dengan pasangan sungguhan; hanya `isTbd` yang jadi `null`). Pembaca membuatnya jadi `Pair.tbd`.
- **Hasil Buat bagan tidak disimpan terpisah** (usulan tech-lead disetujui). Cukup dari sisi babak pertama: topologi
  `logic.md` §18.8 menaruh tiap pasangan lolos di tepat satu slot (2 grup: SF1 = A1 vs B2, SF2 = B1 vs A2; 4 grup: PF1 =
  A1 vs B2, PF2 = C1 vs D2, PF3 = B1 vs A2, PF4 = D1 vs C2), jadi siapa yang lolos, urutannya (A1 atau A2), dan pilihan host
  atas seri semua terbaca dari `pair1`/`pair2` di sana. Pilihan host tidak perlu disimpan sebagai pilihan (AC-G7). "Skor grup
  terkunci" = ada match gugur (`hasBracket`); sebelum Buat bagan tidak ada match gugur sama sekali, jadi tidak ada keadaan
  setengah jadi di simpanan. Tabel grup, seed (`seedOf`), dan peringkat akhir turunan dari match, tidak disimpan.
- **Court per grup tidak disimpan**: `courtId` tiap match grup sudah menentukan jadwal, jadi jadwal tidak bergeser walau
  aturan GU3 berubah di rilis berikutnya. Decoder tidak mengulang `courtsOfGroups`/`layout`: nomor round dan court tidak
  dicocokkan dengan rumus (rumus boleh berubah di 3.8.x tanpa membuat simpanan lama ditolak).
- **Turunan lain tanpa kunci baru**: `byePairIdByRound` selalu kosong (GU5), tanpa `restingPairs`, `resting` kosong,
  `withdrawn` kosong, `extraPutaran` 0 (tanpa Tambah round, `canAddRounds` false di Grup + Gugur). Diakhiri: match `pending`
  jadi `cancelled`, tak ada kunci khusus; `isFinished` seperti biasa.

### Penanda GU15 (app ≤ 3.7.x menolak) — `bye.gg = "1"`

Payload Grup + Gugur menulis `"bye": {"gg": "1"}` (kunci pertama, sebelum nomor round — yang di sini selalu kosong). Pola sama
dengan `bye.sparing`: kunci bukan angka membuat decoder lama melempar. Bukti dari kode (tidak hanya dibaca):

- Decoder 3.7.1 (`527b0ab`, `lib/services/storage/tournament_codec.dart`): `:75` `try {`, `:83-85` hanya kunci persis `sparing`
  yang dibuang dari `bye` (`gg` tertinggal), `:96` `byePairIdByRound: {for (final e in bye.entries) int.parse(e.key): …}` →
  `int.parse('gg')` melempar `FormatException`, `:114-117` `catch (_) { return null; }`. `schema` 2 dan `appVersion` String
  lolos lebih dulu (`:77`), jadi penolakannya memang karena penanda.
- Baris `int.parse(e.key)` untuk `bye` yang sama ada di semua rilis skema 2: bc38717:33, 3.1.0 (10817f4):37, 3.2.0
  (564ea67):74, 3.3.2 (8af509b):88, 3.7.1 (527b0ab):96 (ekspresi `int.parse(e.key): e.value as String` yang sama; perubahan
  sesudah 3.3.2, yaitu 9c8f35f Mexicano dan 0336826 id duplikat sparing, tidak menyentuhnya).
- Dijalankan 2026-11-17: `git archive 527b0ab` ke folder sementara, `flutter test` memanggil `TournamentCodec.decode` 3.7.1:
  payload bersih → terbaca (kontrol); payload dengan `config.groupKnockout` + `phase` **tanpa** penanda → **terbaca** sebagai
  round-robin (bahaya yang dicegah); sama dengan `bye.gg: "1"` → `null`; `bye.gg` saja → `null`. Folder sementara dihapus.
- Penonton ≤ 3.7.x membuka live: `decode` null → `LiveViewStatus.unreadable` (`features/live/live_view_controller.dart`,
  layar "Live tidak bisa dibuka"). Relay tidak berubah (hanya memeriksa `schema` angka dan `tournament` objek, tidak membaca
  `bye`). Host ≤ 3.7.x di box yang sama: `loadActive` null, listener auto-save mengabaikan state null, simpanan tidak
  ditimpa sampai host memulai turnamen baru di versi lama (risiko yang sama dengan Sparing dan Mexicano; `lastFinished`
  Grup + Gugur di versi lama tak terbaca tapi tidak dihapus). Konsekuensi yang diterima: penonton versi lama melihat "Live
  tidak bisa dibuka" (bukan data salah) sampai membuka link sekali lagi setelah update tertarik.
- Penanda ini wajib dipertahankan oleh siapa pun yang menyentuh codec. Nilai "1" = revisi bentuk Grup + Gugur; nilai lain →
  null di 3.8.0 (revisi tak kompatibel berikutnya menaikkannya, app 3.8.0 menolak dengan cara yang sama). Decoder 3.8.0 membuang
  kunci persis `gg` (dan `sparing`) sebelum membaca nomor round; kunci non-angka lain tetap membuat payload rusak.

### Aturan baca (semua pelanggaran = `decode` null, bukan melempar; `canEncode` memakai fungsi yang sama)

Pembaca membedakan **round-robin/lainnya** (tanpa `config.groupKnockout`) dan **Grup + Gugur** (ada). Kunci Grup + Gugur di
keadaan yang salah = rusak, karena tidak ada penulis yang bisa menghasilkannya. Satu fungsi `_isValidGroupKnockout` untuk
`decode` dan `canEncode` (pola `_isValidSparing`); kegagalan `encode` = `UnreadableTournamentError`, store melewati tulisannya.

| # | Kondisi | Contoh payload yang ditolak |
|---|---|---|
| GR1 | `bye.gg` ada tapi bukan `"1"` | `bye: {gg: "2"}`, `{gg: 1}` |
| GR2 | `config.groupKnockout` ada tanpa `bye.gg` = `"1"`, atau `bye.gg` ada tanpa `config.groupKnockout` | round-robin 3.7.x + `bye.gg`; Grup + Gugur tanpa penanda |
| GR3 | `groupKnockout` bersama `mode` ≠ `fixed`, atau `config.clubs`, atau kunci sparing (`club` di pemain, `restingPairs`, `bye.sparing`) | `mode: "mixed"` + `groupKnockout`; Sparing + `groupKnockout` |
| GR4 | `groupKnockout` bukan map; `groups` bukan list berisi tepat 2 atau 4 list-of-String; `thirdPlace` bukan bool; `formats` bukan map | `groups: [["a"]]`, 3 grup, `thirdPlace: "true"` |
| GR5 | `fixedPairs` null/kosong, atau `G` ∉ `GroupStage.groupCountsFor(P)` dengan P = `fixedPairs.length` | 5 pasangan; 8 pasangan 4 grup |
| GR6 | `groups` tidak menutup `fixedPairs` tepat sekali: id di dua grup, duplikat dalam satu grup, id yang bukan `fixedPairs`, pasangan tanpa grup; id `fixedPairs` kembar | `pair-1` di Grup A dan B |
| GR7 | Ukuran grup i ≠ `GroupStage.sizes(P, G)[i]` | 7 pasangan 2 grup sebagai [3, 4] atau [5, 2] |
| GR8 | `formats` tidak persis `{SF, J3, F}` (+ `PF` iff 4 grup), atau nilai bukan `{scoring: nama ScoringMethod, target: int}` yang `isValidKnockout` | `PF` di 2 grup; `SF` tanpa `J3`; Best of 6; Americano 24; Race to 10 |
| GR9 | Id pemain kembar di `config.players`; anggota `fixedPairs` tak ada di `players`; satu pemain di dua pasangan | pemain `p1` dua kali; pasangan memakai `p99` |
| GR10 | Match tanpa `phase` di Grup + Gugur, atau `phase` di turnamen lain; `phase` bukan String, kode tak dikenal, grup di luar `groups.length`, `PF*` di 2 grup | `phase: "E"`, `"C"` di 2 grup, `"PF1"` di 2 grup, `phase` di round-robin |
| GR11 | Match `GroupPhase(g)`: sisi `null`, atau sisi ≠ (nilai) `fixedPairs` dengan id itu, atau bukan anggota `groups[g]`, atau dua sisi sama, atau dua pasangan itu bertemu dua kali di grup yang sama | match grup A berisi pasangan grup B |
| GR12 | Himpunan kode match gugur bukan kosong atau tepat susunan `layout`: 2 grup `{SF1, SF2, F}`, 4 grup `{PF1..PF4, SF1, SF2, F}`, plus `J3` iff `thirdPlace`; kode ganda | `J3` padahal `thirdPlace: false`; PF1–PF3 tanpa PF4; dua `F` |
| GR13 | Urutan round: ada round gugur ≤ round grup terbesar; round babak berikutnya ≤ round salah satu sumbernya (PF→SF, SF→F dan J3) | Final di round yang sama dengan SF |
| GR14 | Match babak pertama (PF di 4 grup, SF di 2 grup) bersisi `null`, atau sisi seed (A1, B2, …) bukan anggota grup huruf itu, atau slot 1 dan 2 satu grup berisi pasangan yang sama | `pair1: null` di SF1; A1 dan A2 pasangan yang sama |
| GR15 | Sisi babak lanjut ≠ `KnockoutBracket.resolve` (pemenang/kalah dari `winnerPairId` sumber; sumber belum punya hasil → `null`); `null` di match berstatus `done`/`walkover` | Final berisi pemenang SF yang salah; match `done` bersisi `null` |
| GR16 | Match gugur `done`/`walkover` tanpa `winnerPairId` (I9) | Final Americano 24–24 `done` |
| GR17 | Di Grup + Gugur: `bye` (selain `gg`) tidak kosong, ada `restingPairs`, `resting` tidak kosong, `withdrawn` tidak kosong, atau `extraPutaran` ≠ 0 | `bye: {gg: "1", "3": "pair-1"}`, `extraPutaran: 1` |

Yang **tidak** diperiksa (keadaan, bukan bentuk): siapa sebenarnya juara grup dan benarkah yang lolos = dua teratas (pilihan host
dan head-to-head tidak bisa diverifikasi; payload dengan lolos "salah" tetap sah), setiap pasangan grup bertemu tepat sekali
(I2; yang dijaga hanya "paling sekali" dan hanya sesama anggota, supaya penulis yang kelak menghapus match yang tak jadi
dimainkan tidak membuat simpanannya ditolak), nomor round/court tiap match, `matchNumberInRound`, `courtId` ada di `config.courts`
(sama dengan mode lain), match grup masih `pending` setelah ada bagan, pasangan di dua match pada round yang sama (I4), skor
sah per format (`withScore` sudah menolak di layar; membaca tidak menolak data yang masih bisa ditampilkan). Helper model
(`groupOfPair`, `seedOf`, `formatFor`) harus **total**: id tak dikenal → null/dilewati, tidak pernah melempar. Aturan umum yang
sudah ada tetap berlaku (`roundNumber` 1..1000, `schema`/`appVersion`).

Penulisan: `encode(decode(x)) == x` untuk payload Grup + Gugur yang sah (urutan kunci tetap: `groupKnockout` sesudah `fixedPairs`,
di dalamnya `groups`, `formats` (urutan PF, SF, J3, F), `thirdPlace`; `bye.gg` kunci pertama `bye`; `phase` sesudah `woReason`).
Turnamen lain: tidak satu pun kunci baru ditulis dan `null` hanya untuk `Pair.tbd`, jadi byte-sama dengan 3.7.x.

### Pengaturan terakhir (19i) — `settings.<olahraga>`

Diingat: Grup + Gugur atau round-robin, jumlah grup, format tiap babak, juara 3. Kunci opsional baru `groupKnockout` di JSON
**`v` tetap 1** (tidak naik: 3.7.x tetap membaca entri itu dan mengabaikan kunci yang tak dikenalnya, sehingga membacanya
sebagai Fixed biasa; menaikkan `v` hanya membuat 3.7.x membuang seluruh entri, tanpa untung):

```json
{ "v": 1, "mode": "fixed", "scoring": "raceTo", "target": 6, "duration": 15, "courts": [ "..." ],
  "groupKnockout": { "groupCount": 4, "thirdPlace": false,
    "formats": { "PF": {"scoring": "raceTo", "target": 5}, "SF": {"scoring": "raceTo", "target": 6},
                 "J3": {"scoring": "raceTo", "target": 4}, "F": {"scoring": "raceTo", "target": 9} } } }
```

- Ditulis hanya kalau turnamen yang dimulai Grup + Gugur (di `startIfNeeded`, panggilan tunggal yang sama, bukan mutator);
  kunci tidak ada = round-robin dan kunci tidak ditulis untuk turnamen lain, jadi entri 3.7.x dan entri round-robin 3.8.0
  byte-sama. Anggota grup tidak diingat (tidak pernah ikut pengaturan).
- Validasi (satu pelanggaran = seluruh entri tak terbaca, konvensi tabel di atas): `groupKnockout` map; `mode` = `fixed`;
  `groupCount` int 2 atau 4; `thirdPlace` bool; `formats` persis `{SF, J3, F}` (+ `PF` iff `groupCount` 4) dengan
  `isValidKnockout`. Batas 16 KB yang ada tetap.
- Tidak disimpan sebagai pilihan yang pasti berlaku: Konfigurasi menurunkan saat dibaca, tanpa mengubah simpanan. 4 grup tapi
  P < 12 → 2 grup dan format `PF` dibuang (19i, asumsi designer); Sparing (`LastSettings.forSparing`) membuang `groupKnockout`
  (GU14), seperti Mexicano jatuh ke Mixed; turunan itu tugas GG-5 di sisi layar, bukan di `read`.
- Versi lama: 3.7.x membaca entri ini sebagai Fixed biasa (kunci `groupKnockout` diabaikan) dan menimpanya tanpa kunci saat
  turnamen berikutnya dimulai: hilangnya pilihan Grup + Gugur saat downgrade tidak berbahaya.

### Ukuran

Terbesar: 30 pemain, 2 grup (8 + 7 pasangan, 49 match grup) + 2 SF, Final, Juara 3 = 53 match; ±660 B per match (id UUID)
≈ 35 KB, jauh di bawah `MAX_BYTES` relay 256 KB (GG-3 menulis angka sebenarnya di komentar test). Match tbd lebih kecil
(sisi `null`). Tidak ada batas baru; jumlah match gugur dibatasi aturan GR12 (≤ 8).

### Test wajib (GG-3, `test/services/group_knockout_codec_test.dart`; nama memakai id aturan/AC)

- AC-G16 fixture literal 3.7.x (round-robin Fixed dengan `extraPutaran`, Sparing, Mexicano, Mixed dengan `withdrawn`) terbaca
  dan ter-encode **byte-sama**; encode turnamen lain tanpa `groupKnockout`, `phase`, `gg`, dan tanpa `null` di `pair1`/`pair2`.
- AC-G15 round trip `encode(decode(x)) == x` di tiga keadaan (fase grup 20b, setelah Buat bagan 21a, tengah gugur 21c SF1),
  setelah diakhiri (21t, match gugur `cancelled` bersisi `null`), dan 4 grup (16B 21w–21y, PF terisi, Final + Juara 3 bersisi
  tbd), 4 grup 3 court (16B varian), tanpa juara 3 (21q), 1 court (21s), WO di SF (21o).
- Satu test ditolak per aturan **GR1–GR17**, dari payload sah yang diubah satu bagian (varian contoh di tabel), termasuk dua
  varian GR8 (`PF` di 2 grup; `Best of 6`) dan GR6 (dua grup / tanpa grup); tiap kasus: `decode` null, tidak melempar, dan
  `canEncode` false untuk model yang setara (`encode` melempar `UnreadableTournamentError`).
- Payload terpotong, `groupKnockout: null`, `groups` bertipe salah, `phase: 5`, `pair1: "x"` → null (tanpa melempar).
- **Penanda GU15**: payload Grup + Gugur sah, dibaca oleh salinan aturan decoder 3.7.1 (fungsi test yang meniru `:83-96`:
  buang kunci `sparing`, `int.parse` tiap kunci `bye`) → null; payload sama tanpa `bye.gg` → terbaca oleh salinan itu (membuktikan
  penanda yang menolaknya, bukan hal lain); decoder 3.8.0 membuang `gg` sebelum nomor round dan menolak kunci non-angka lain
  (`bye: {gg: "1", x: "1"}` → null). Pola `sparing_codec_test`.
- `bye.gg` pada round-robin dan pada Sparing → null (GR2/GR3), JSON sparing tetap memakai `sparing`, bukan `gg`.
- `LastSettings` (di `last_settings_test.dart` atau berkas codec): round trip dengan `groupKnockout` (2 dan 4 grup, juara 3
  mati); entri 3.7.x/round-robin tanpa kunci terbaca sebagai round-robin dan ter-`toJson` byte-sama; tiap baris validasi di
  atas → null (`mode` mixed, `groupCount` 3, `PF` di 2 grup, Best of 6, `thirdPlace` bukan bool); `v: 2` tetap null.
- Ukuran: 30 pemain 2 grup + bagan lengkap, encode < 256 KB (tulis angka sebenarnya).
- Properti (boleh digabung dengan GG-4): setiap state yang dihasilkan rangkaian skor/WO/ubah-skor acak `KnockoutBracket` lolos
  `canEncode` dan `decode(encode(x)) == x`.

## Kosongkan skor / Hapus WO + Point % (3.9.0, MINOR)

Tanpa kunci baru, `schemaVersion` tetap 2 (keputusan 126, 128 #9; spec `design/spec/logic.md` §19.9). Keadaan baru yang
bisa tersimpan sejak 3.9.0 tetap sah di aturan baca lama: round Fixed lama yang dikosongkan (match kembali `pending` di
tengah turnamen) dan SF gugur yang dikosongkan/dihapus WO-nya (babak sesudahnya kembali `tbd`) lolos GR13–GR16, jadi app
3.8.x membukanya. Metode Klasemen (Point %) tidak disimpan dan tidak ada di payload live.

## Group - Playoff fleksibel (3.10.0, MINOR)

**Final (dba, GP-0, 2026-11-23).** `schemaVersion` tetap 2 (keputusan 135–154; tidak ada bentuk yang memaksa naik, jadi tidak
ada keputusan MAJOR untuk host). Semua tambahan opsional atau berupa rentang nilai baru; encode round-robin, Mixed, Mexicano,
Sparing, serta Group - Playoff **2 dan 4 grup** byte-sama dengan 3.9.1 (selain `appVersion`). `bye.gg` tetap `"1"`. Aturan
produk: PRD §16 (16.10), §8.1, `design/spec/logic.md` §21 (21.9 draf). Di sini hanya bentuk simpanan dan aturan baca.

### Keputusan

| Pokok | Keputusan | Alasan |
|---|---|---|
| `schemaVersion` | tetap 2, `bye.gg` tetap `"1"` | pembaca 3.9.1 menolak 3 grup sendiri lewat GR5 (null, tanpa crash); 2 dan 4 grup tetap bentuk lama. Penanda baru (`gg: "2"`) hanya akan membuat 3.10.0 menolak data yang 3.9.1 bisa tampilkan dengan benar |
| Kode simpanan "PF" | tetap `PF1`..`PF4`, kunci `formats.PF`, kunci pengaturan terakhir `PF`; "QF" hanya teks UI | `_readPhase` 3.9.1 melempar untuk kode tak dikenal (`QF1` → seluruh turnamen 4 grup null); dua kode berarti dua jalur di decoder. `KnockoutPhase.code` punya switch sendiri, bukan `codePrefix` (GP-1) |
| `wildcards` (GR18) | **disimpan**: `config.groupKnockout.wildcards` = `[idWC1, idWC2]` | lihat di bawah |
| Pilihan host atas seri | tidak disimpan sebagai pilihan; hasilnya (siapa lolos, urutan WC) terbaca dari bagan + `wildcards` | sama dengan 3.8.0 (AC-G7) |
| J1, J2, J3, grup asal WC | diturunkan dari `pair1` QF1, QF3, QF4 dan `groups`, tidak disimpan | satu sumber kebenaran (match); GR19 memeriksa kecocokannya |
| Court per grup | tidak disimpan; `courtId` match sudah menentukan (16.10 terpenuhi) | sama dengan 3.8.0 |
| `groups.length` 3 | sah; GR5 memakai `decodableGroupCounts(P)` | data 2 × 3 dan 4 × 3 (3.8.x–3.9.x) tetap terbaca (AC-G29) |
| 2/4 grup 32 pemain (16 pasangan) di 3.9.x | **ditampilkan**, tidak ditolak | lihat "App 3.9.x" |
| 3 grup di 3.9.x | **ditolak** (null) | lihat "App 3.9.x" |

**Kenapa `wildcards` disimpan, bukan diturunkan.** (1) Urutan WC1/WC2 **tidak bisa dipulihkan dari match**: himpunan
{QF1.pair2, QF3.pair2} sama untuk bagan tanpa tukar dan dengan tukar, dan kedua pembacaan bisa sama-sama lolos aturan tukar
(mis. WC dari grup J2 dan J3: tanpa tukar WC1 = QF1.pair2; dengan tukar WC1 = QF3.pair2). Label "WC1/WC2" di Klasemen, Detail,
dan poster butuh urutannya. (2) Menurunkannya dari skor grup memanggil mesin peringkat (Win %/Point %, selisih per match,
huruf grup) dan membuat bacaan simpanan bergantung pada rumus yang boleh berubah di rilis berikutnya; prinsip 3.8.0 (court
per grup tidak dihitung ulang) berlaku sama. (3) PRD 16.10 meminta bagan tidak dihitung ulang saat dibuka. Biaya: satu kunci
opsional ±100 B, hanya di 3 grup setelah Buat bagan. Pembaca 3.9.x tidak pernah melihatnya (3 grup sudah ditolak).

### Bentuk

Hanya yang berubah dari "Grup + Gugur (3.8.0)":

```json
"groupKnockout": {
  "groups": [ ["pair-1","pair-4","..."], ["pair-2","pair-5","..."], ["pair-3","pair-6","..."] ],
  "formats": { "PF": {"scoring":"raceTo","target":5}, "SF": {"..":"."}, "J3": {"..":"."}, "F": {"..":"."} },
  "thirdPlace": true,
  "wildcards": ["pair-9", "pair-11"] }
```

- `groups`: 2, 3, atau 4 list; tiap list urut round-robin. `groupCount` tetap tidak disimpan (= `groups.length`).
- `formats`: `{SF, J3, F}` plus `PF` **iff G ≥ 3** (dulu iff G = 4). Urutan tulis PF, SF, J3, F.
- `wildcards` (kunci terakhir di `groupKnockout`, sesudah `thirdPlace`): `[WC1, WC2]` id pasangan **dalam urutan seeding
  sebelum tukar** (bukan urutan sisi di bagan). Ditulis iff `wildcards` non-kosong di model; model mengisinya hanya di 3 grup
  dan di `state =` yang sama dengan match bagan pertama (jebakan 21.12 #1: `copyWith` membawanya, ubah format/juara 3
  mempertahankannya). Tidak ada kunci `wildcards: []`.
- `matches[].phase`: `PF1`..`PF4` sah di G ≥ 3; huruf grup A..C di 3 grup. Match 3 grup memakai topologi logic.md §21.6:
  QF1 = J1 vs WC (1), QF2 = R(J2) vs R(J3), QF3 = J2 vs WC (2), QF4 = J3 vs R(J1); SF1 = W(QF1) vs W(QF2), SF2 = W(QF3) vs W(QF4);
  (1)/(2) = WC1/WC2 atau tertukar. Tidak ada kunci lain (juara 3 mati/nyala dan format babak yang diubah, G16, hanya mengubah
  `thirdPlace`, ada/tidaknya match `J3` dan `formats`).

### Aturan baca baru dan yang berubah (pelanggaran = `decode` null, bukan melempar; `canEncode` memakai fungsi yang sama)

Tabel GR1–GR17 berlaku seperti di 3.8.0 kecuali baris berikut. Satu fungsi `_isValidGroupKnockout` untuk `decode` dan `canEncode`.

| # | Perubahan / aturan | Contoh payload yang ditolak |
|---|---|---|
| GR4 | `groups` list 2, **3**, atau 4 list-of-String; `wildcards` (kalau ada) list berisi tepat 2 String | `groups` 5 list; `wildcards: ["a"]`, `wildcards: "a"` |
| GR5 | `G` ∈ `GroupStage.decodableGroupCounts(P)` (P = `fixedPairs.length`), bukan `groupCountsFor`: P 6–11 → [2]; P 12–16 → [2, 3, 4]; P > 16 → [] (security W4). G = 3 sah hanya dari P ≥ 12 (ukuran ≥ 4); 2 × 3 dan 4 × 3 lama tetap lolos | 3 grup dengan 11 pasangan; 4 grup dengan 8 pasangan |
| GR8 | `formats` persis `{SF, J3, F}` plus `PF` iff G ≥ 3 | `PF` di 2 grup; 3 grup tanpa `PF` |
| GR10 | `PF*` sah iff G ≥ 3; huruf grup < G | `PF1` di 2 grup; `"D"` di 3 grup |
| GR12 | himpunan kode gugur: 2 grup `{SF1, SF2, F}`; **3 dan 4 grup** `{PF1..PF4, SF1, SF2, F}`; plus `J3` iff `thirdPlace` | 3 grup tanpa PF4 |
| GR14 | 2 dan 4 grup tetap (sisi seed anggota grup huruf itu). **3 grup memakai GR19** | – |
| GR18 | `groupKnockout.wildcards`: ada iff G = 3 **dan** sudah ada match gugur; di 2/4 grup (termasuk `[]`) atau 3 grup tanpa bagan → ditolak; 3 grup dengan bagan tanpa `wildcards` → ditolak (label WC tak bisa dipulihkan). Dua id berbeda, anggota `groups`, dari dua grup berbeda | `wildcards` di 4 grup; WC1 = WC2; dua WC satu grup; id bukan anggota grup |
| GR19 | Babak pertama 3 grup (QF1–QF4, semua sisi non-`null`): J1 = QF1.pair1, J2 = QF3.pair1, J3 = QF4.pair1 dari **tiga grup berbeda**; QF4.pair2 segrup J1, QF2.pair1 segrup J2, QF2.pair2 segrup J3 (runner-up); delapan pasangan di QF1–QF4 berbeda semua (jadi WC bukan J atau R); tukar = `group(WC1) = group(J1)` atau `group(WC2) = group(J2)`, dan {QF1.pair2, QF3.pair2} = (tanpa tukar) `[WC1, WC2]` / (tukar) `[WC2, WC1]`; tidak ada QF yang mempertemukan dua pasangan segrup | J1 dan J2 satu grup; QF1.pair2 = WC2 padahal tidak perlu tukar; QF2 mempertemukan dua pasangan segrup; WC = R(J1) |

Total: `groupOfPair` dan helper lain tidak melempar untuk id tak dikenal (null → ditolak). GR19 diperiksa dengan `groups`, bukan
`KnockoutBracket.sources` (bentuk sumber 3 grup bebas di GP-2); GR15/GR16 tetap lewat `KnockoutBracket.isResolved`/`resolve`.

Yang **tidak** diperiksa (sama dengan 3.8.0, keadaan bukan bentuk): benarkah J1–J3 berurut menurut metode Playoff, benarkah dua WC
adalah dua peringkat 3 terbaik, dan apakah pilihan host atas seri sah. Payload dengan lolos "salah" tetap sah. Jumlah pemain
(maksimal 32) **tidak** diperiksa decoder (sekarang pun tidak): batasnya di layar dan `maxPlayers`.

### App 3.9.x terhadap simpanan/payload 3.10.0 (AC-B8, AC-G29)

Dasar: `lib/` di HEAD identik dengan commit rilis 3.9.1 (`5d2c06e`, `git diff 5d2c06e HEAD -- lib` kosong); di sana
`GroupStage.groupCountsFor` = `< 6 → []`, `< 12 → [2]`, selain itu `[2, 4]` (tanpa batas atas), dipanggil di
`tournament_codec.dart:183` (GR5), dan `_readPhase` hanya mengenal `A–D, PF1–PF4, SF1, SF2, F, J3`. Dibuktikan dengan membaca
kode (versi lama tidak dijalankan di sini); GP-4 membuktikannya dengan test (di bawah).

| Kasus di 3.10.0 | Decoder 3.9.1 | Keputusan |
|---|---|---|
| 3 grup (P 12–16), sebelum atau sesudah Buat bagan | `groupCountsFor(P)` = [2, 4] ∌ 3 → GR5 `return false` → **null** | tolak (tanpa perubahan; PRD 16.10 meminta ini) |
| 2 grup 8 + 8 atau 4 grup 4 × 4 (16 pasangan, 32 pemain) | `groupCountsFor(16)` = [2, 4], ukuran = `sizes`, `PF` iff 4 grup → **terbaca**, label lama ("PF1", "Juara") | **tampil**: tidak ada alasan menolak data yang benar; menolak butuh penanda baru yang juga memutus 3.10.0 → 3.10.0 |
| 2/4 grup ≤ 15 pasangan, ubah format/juara 3 (G16) | bentuk lama (`formats`, `thirdPlace`, ada/tidaknya `J3`) → terbaca | tampil |
| Round-robin, Mixed, Mexicano, Sparing 31–32 pemain | decoder tidak memeriksa jumlah pemain → **terbaca**; Kelola pemain 3.9.x dengan 32 aktif: Tambah mati (`limit` 30), tidak crash | tampil |
| Pengaturan terakhir `groupCount: 3` | `_readKnockout`: `count != 2 && count != 4` → melempar → `read` null | seluruh entri dibuang → default (court dan format ikut hilang sekali); tidak berbahaya, ditimpa saat turnamen berikutnya dimulai |

Konsekuensi yang diterima (pola yang sama dengan Mexicano/GU15): penonton 3.9.x di tautan live 3 grup melihat "Live tidak
bisa dibuka" (bukan data salah) sampai app diperbarui; host 3.9.x di box yang sama: `loadActive` null, listener auto-save
mengabaikan state null, simpanan tidak ditimpa sampai host memulai turnamen baru di versi lama. Kunci `wildcards` tidak pernah
sampai ke pembaca 3.9.x (hanya ada di 3 grup, sudah ditolak lebih dulu).

### Pengaturan terakhir (`settings.<olahraga>.groupKnockout`, `v` tetap 1)

- `groupCount` int 2, **3**, atau 4; `formats` persis `{SF, J3, F}` plus `PF` iff `groupCount` ≥ 3 (kunci tetap `PF`, tidak
  `QF`). Kunci lain, `thirdPlace` bool, batas 16 KB, dan "satu pelanggaran = seluruh entri tak terbaca" tidak berubah. `v`
  tidak naik: 3.9.x membuang entri 3 grup (default) tanpa crash, sedangkan menaikkan `v` membuang semua entri 3.10.0 di app
  lama tanpa untung.
- Turunan saat dibaca (bukan di `read`, yang tidak tahu P): Konfigurasi memanggil `GroupStage.fallbackGroupCount(P, groupCount)`
  (satu fungsi yang sama dengan sheet Fase grup, GP9): pilihan yang tak sah untuk P turun ke G terbesar ≤ pilihan di
  `groupCountsFor(P)` (3 grup 24 → 20 pemain = 2; 4 grup 32 → 30 = 3; 4 grup 32 → 22 = 2), daftar kosong → Round-robin.
  Menggantikan aturan lama "4 grup dan P < 12 → 2". Format `PF` dibuang bila hasilnya 2 grup; simpanan tidak diubah.
- Entri 3.9.x (`groupCount` 2/4) terbaca apa adanya dan ter-`toJson` byte-sama.

### Ukuran payload live (AC-B9)

Terukur 2026-11-24 (`test/services/live_payload_size_test.dart`, GP-4; angka dari review tech-lead): id UUID, semua match
berskor, `utf8.encode(encode(active)).length`; ±610 B per match, Mixed 8 court ±4,9 KB per round.

| Kasus (32 pemain) | Match | Ukuran |
|---|---|---|
| Group - Playoff 2 grup × 8 + bagan | 60 | 60 KB |
| Group - Playoff 3 grup [6, 5, 5] + bagan / 4 × 4 + bagan | 43 / 32 | 47 / 38 KB |
| Fixed 16 pasangan round-robin, 2 court | 120 | 81 KB |
| Mixed 32/8 court, 16 round | 128 | 82 KB |
| Mixed 32/1 court, 30 round + istirahat 28 id/round | 30 | 57 KB |
| Fixed 16 pasangan + 1 / 2 putaran tambahan | 240 / 360 | 155 / 230 KB |
| Mixed 32/8 court, 50 round | 400 | 248 KB |

Batas relay `MAX_BYTES` = 256 KB (`relay/src/index.js:14`; relay tidak berubah). Kasus dasar semua di bawah 128 KB (separuh batas,
margin untuk id/nama lebih panjang). Di atas 128 KB: Fixed 16 pasangan dengan ≥ 1 putaran tambahan (Tambah round tidak berbatas) dan
Mixed 32/8 court > ±26 round; di atas 256 KB (Fixed ≥ 3 putaran tambahan ±305 KB, Mixed 32/8 court > ±52 round) `push` dijawab 413,
ditangkap `LiveHostController._send` tanpa coba ulang (GP-13, keputusan 156; `start()` → toast 12s "Data terlalu besar · live belum
dimulai", GP-13b): penonton berhenti melihat pembaruan, turnamen lokal tidak terganggu. Risiko yang sudah ada untuk ≤ 30 pemain dengan skala
lebih kecil; tidak diperbaiki di 3.10.0 (lihat laporan: usulan menaikkan `MAX_BYTES` setelah memeriksa batas penyimpanan Durable
Object, belum diverifikasi di sini). Komentar "30 pemain" di `relay/src/index.js:14` boleh diperbarui tanpa deploy.

### Test wajib (GP-4, `test/services/group_knockout_codec_test.dart`, `last_settings_group_knockout_test.dart`, `live_payload_size_test.dart`; nama memakai id aturan/AC)

- **AC-G29** fixture literal 3.9.x: 2 × 3 (P = 6) dan 4 × 3 (P = 12) terbaca, ter-encode byte-sama (selain `appVersion` bila ditulis
  ulang), dilanjutkan sampai Final (bagan huruf); encode 2 dan 4 grup di 3.10.0 tidak memuat `wildcards` dan tidak memuat teks "QF"
  (kode tetap `PF1`..`PF4`, `formats.PF`).
- **GR4/GR5/GR8/GR10/GR12** untuk 3 grup: satu test ditolak per baris tabel (P = 11 dengan 3 grup, 3 grup tanpa/dengan `PF` salah,
  `"D"` di 3 grup, `PF4` hilang); P = 12, 13, 14, 15, 16 dengan 3 grup terbaca (sebelum dan sesudah bagan); `canEncode` false untuk
  model yang setara (`encode` melempar `UnreadableTournamentError`).
- **GR18** `wildcards`: round trip 16G (tanpa tukar), 16G-iii (pilihan host), varian tukar WC1 segrup J1, tukar WC2 segrup J2, tukar
  keduanya, 3 grup dengan juara 3 mati, di tengah gugur dan setelah diakhiri; `encode(decode(x)) == x`. Ditolak: di 2 grup, di 4
  grup, `[]`, 3 grup dengan bagan tanpa kunci, 3 grup tanpa bagan dengan kunci, satu id, tiga id, id sama, id bukan anggota grup,
  dua WC satu grup, bertipe salah.
- **GR19** satu test ditolak per kalimat aturan (J dari grup sama, R(J) tak segrup, id ganda di QF1–QF4, QF1/QF3.pair2 tertukar,
  QF segrup, sisi `null`). `wildcards` terbalik dengan QF yang sama diterima: bagan hanya ditentukan himpunan WC, urutan hanya
  mengubah label WC1/WC2 (keadaan, bukan bentuk; review GP-4 2026-11-24).
- Ubah format babak/juara 3 3 grup (G16) mempertahankan `wildcards` (21.12 #1); AC-G28 lewat decode ulang.
- **AC-B8 lintas versi**: salinan aturan decoder 3.9.1 di test (`groupCountsFor` lama = `< 6 → [], < 12 → [2], [2, 4]`, `_readPhase`
  lama) membaca payload 3.10.0: 3 grup → null; 2 × 8 dan 4 × 4 (16 pasangan) → terbaca; Mixed/round-robin 32 pemain → terbaca;
  `last_settings` `groupCount: 3` → null di aturan lama (`count != 2 && count != 4`). Sekali sebelum merge, jalankan juga decoder asli:
  `git archive 5d2c06e` ke folder sementara di dalam proyek, `flutter test` memanggil `TournamentCodec.decode` dengan fixture 3.10.0
  (pola "Penanda GU15"), lalu hapus folder. **Dijalankan 2026-11-24 (review GP-4):** 3 grup → null tanpa melempar; 2 × 8, 4 × 4,
  2 grup 15 pasangan, Mixed/round-robin 32 → terbaca dan ter-encode byte-sama; `last_settings` 3 grup → dibuang. Arah sebaliknya:
  simpanan encoder 3.9.1 asli (2 × 3, 4 × 3 sebelum bagan dan di tengah gugur) terbaca 3.10.0, byte-sama selain `appVersion`.
- `last_settings`: `groupCount: 3` round trip; `PF` wajib iff ≥ 3; `groupCount: 5` / `PF` di 2 grup → null; entri 3.9.x byte-sama;
  `fallbackGroupCount` dipakai (3 grup 24 → 20 pemain = 2, 4 grup 32 → 22 = 2, daftar kosong → round-robin).
- **AC-B9 ukuran**: encode tiap baris tabel ukuran kasus dasar `< 128 * 1024`; Fixed 16 pasangan + 2 putaran tambahan dan Mixed 32/8 court 50
  round `< 256 * 1024`; tulis angka terukur di komentar test; semua `decode(encode(x)) != null`.
- Properti: state acak `KnockoutBracket` 3 grup (skor/WO/ubah-skor/kosongkan) selalu lolos `canEncode` dan `decode(encode(x)) == x`.

## Co-host (3.11.0, MINOR)

Dikodekan di 3.11.0 (CH-0b…CH-16b, 2026-12-22); bagian ini ditulis sebelum kode dan tetap berlaku. Spec: `design/spec/logic.md` §22 (22.5.4 batas ukuran, 22.6 data, 22.7 mode co-host, 22.8a serah), task CH-0b dan
CH-1…CH-17 di `docs/tasks.md`. Ditulis dba 2026-12-10 sebelum kode; usulan dba (a)–(e) **diterima tech-lead 2026-12-10 dan
sudah masuk spec** (22.6, 22.8a), jadi tidak ada lagi yang bertanda usulan di bagian ini, kecuali yang ditulis eksplisit
sebagai usulan perubahan spec di "Batas ukuran 22.5.4". Belum ada kode: diverifikasi dengan membaca
`tournament_store.dart`, `tournament_codec.dart`, `LiveSession.fromJson` (`live_relay.dart`), `LiveHostController`, dan
sumber `hive-2.2.3` (backend web). Nomor langkah klaim di bawah = spec 22.8a (langkah 4.1–4.4 simpan, 5 = R17, 6 = boot).

### Verdict `schemaVersion`

**Tetap 2, rilis MINOR.** Alasan: payload turnamen (`active`, `lastFinished`, payload live) tidak berubah bentuk; yang
bertambah hanya kunci opsional di JSON `live` dan satu kunci Hive baru yang tidak dibaca app lama. Tidak ada baris
tabel "Riwayat bentuk simpanan" yang berubah perlakuan decoder, jadi tidak ada fixture skema baru; yang ditambah adalah
fixture `live` (lihat "Test wajib"). `TournamentCodec.appVersionOf` (CH-3) hanya membaca `appVersion` mentah dan tidak
mengubah encode/decode. Kalau implementasi ternyata menyentuh `encode`/`decode` turnamen (mis. kunci baru di
`tournament`), berhenti: itu keputusan MAJOR dan kembali ke host. **Satu pengecualian yang sudah ada di spec (22.5.4):
batas ukuran** menambah aturan baca (bentuk raksasa = rusak), tanpa mengubah bentuk tulis; syaratnya tidak ada simpanan
sah yang tertolak. Hasil pemeriksaan dba (CH-0b, 2026-12-10) dan angka final tech-lead ada di "Batas ukuran 22.5.4":
tiap batas aman terhadap semua penulis sejak 2.0.0, dengan risiko residu yang diterima (simpanan ≤ 3.10 dengan > 128
pemain total atau nama > 1000 unit tidak terbaca lagi).

### Bentuk simpanan

Box Hive `tournament`, semua nilai String JSON seperti sekarang:

| Kunci | Bentuk | Perubahan |
|---|---|---|
| `active`, `lastFinished` | payload `TournamentCodec` skema 2 | tidak ada; `appVersion` tertulis `3.11.0` |
| `live` | `{tournamentId, code, token, sentAt?}` + opsional `coHosts: [{"slot": 1, "id": "4HTW", "dead": false}]`, `takeover: true`, `claim: true`, `promoted: true`, `gen: "<16 hex>"` | lima kunci baru, semuanya opsional, bawaan `[]`/`false`/`false`/`false`/`null`; `promoted` (keputusan 182) = turnamen aktif hasil klaim serah, ditulis bersama pembuangan `claim` saat R17 `200`/pemulihan boot, terikat `tournamentId` jadi gugur sendiri saat slot aktif berganti, dasar toast/tombol "Buka di browser" setelah muat ulang; `gen` = generasi DO live itu (I-CH9), dari jawaban R1/R2/R9 atau amplop pertama |
| `liveTrash` | `[{"code": "K7M2QX", "token": "<64 hex>"}, …]` ≤ 4 | kunci baru; tak ada/rusak = `[]` |
| `claimUndo` | `{"active": "<raw>"?, "lastFinished": "<raw>"?, "live": "<raw>"?}` (salinan mentah, kunci yang tidak ada = tidak ditulis) | kunci baru, hanya ada selama klaim serah berjalan (22.8a langkah 4.1 sampai `200`); tidak dibaca app lama |
| `settings.<olahraga>` | tidak berubah | – |

Tidak disimpan: token co-host `T`, PIN, sesi tab `S`, `rev`, `meta`, status co-host `ready`/`app`/`active` (semuanya
dari amplop relay). `sessionStorage` `mabar.cohost.<KODE>` = `{"t": T, "s": S}` bukan simpanan turnamen (web saja,
hilang saat tab ditutup).

Aturan baca `LiveSession.fromJson` (satu fungsi, tidak melempar):

- Tiga kunci lama (`tournamentId`, `code`, `token`) tetap wajib; rusak = `null` seperti sekarang.
- **Kunci baru dibaca per kunci** (22.6, dba (e)): `coHosts` bukan list, `takeover`/`claim` bukan bool, `gen` bukan
  String 16 hex → kunci itu pakai nilai bawaan, **sesi tidak dibuang**. Membuang seluruh sesi karena satu field opsional rusak memutus host dari
  linknya sementara co-host tetap terdaftar di relay; nilai bawaan paling aman (relay tetap sumber kebenaran daftar co-host,
  amplop menimpa `coHosts` di sync pertama).
- `gen`: persis 16 karakter `[0-9a-f]`, selain itu `null`. `gen` null = "belum diketahui": cek `gen` sebelum pelepasan
  (22.8a, I-CH9) lolos, dan tab menerima `gen` amplop pertama. Disimpan supaya HP yang di-boot ulang tetap bisa
  membedakan "live hilang dan dibuat ulang" (`gen` beda) dari "host sudah pindah" (`hostKey` beda).
- `coHosts`: entri yang bukan `{slot int 1..2, id 4 huruf alfabet kode live, dead bool}` dibuang satu per satu; slot
  kembar → yang pertama; lebih dari 2 entri → 2 pertama. `claim: true` hanya berlaku bersama token 64 hex.
- `liveTrash`: entri dengan `code` bukan 6 huruf alfabet kode atau `token` bukan 64 hex dibuang; entri ke-5 dan seterusnya
  dibuang (tertua dulu). Tak terbaca = `[]`. Penulisan gagal ditelan (pola `saveLastSettings`): tidak boleh
  menggagalkan Hapus & mulai baru.
- `LiveHostController` tidak pernah memuat sesi `claim: true` (22.6): token `H` belum tentu berlaku di relay, dan
  `_onTournament` 3.10 memanggil `DELETE` dengan token sesi kalau `tournamentId` ≠ turnamen aktif. Sesi `claim` hanya
  diselesaikan boot (22.8a langkah 6).
- `toJson` hanya menulis kunci opsional kalau bukan nilai bawaan, jadi sesi mode sendiri byte-sama dengan 3.10
  (AC-CH1 dan test fixture 3.10 tetap lolos).

### Kompatibilitas

1. **App 3.10 membaca simpanan 3.11 (turun versi, atau PWA lama di HP lain): aman.** `LiveSession.fromJson` hanya
   mengambil `tournamentId`/`code`/`token`/`sentAt` dari `Map` (kunci lain tidak disentuh), `liveTrash`/`claimUndo` tidak
   pernah dibaca (Hive tidak menghapus kunci asing), dan `active`/`lastFinished` skema 2 tetap terbaca (codec hanya
   memeriksa `schema == 2` dan `appVersion` String; `MAJOR.MINOR` bukan syarat baca). Dua akibat yang sengaja dan
   diterima: (a) 3.10 menulis ulang `live` lewat `sent()` yang **membuang** `coHosts`/`takeover`/`claim`; kirimannya tanpa
   `If-Match` = takeover (R5), co-host dicabut dan host menang, jadi simpanan dan relay tetap konsisten; naik lagi
   ke 3.11 = mode sendiri. (b) `claim: true` yang terbaca 3.10 dianggap sesi biasa; kalau R17 belum terjadi, relay
   menjawab 403 dan sesi mati seperti 3.10 menangani token salah. Satu hal yang **tidak** aman di 3.10 dan bukan
   perubahan baru: `_onTournament` memanggil `DELETE` dengan token sesi kalau `live.tournamentId` ≠ turnamen aktif
   dan bukan turnamen terakhir. Karena itu sesi `claim: true` dengan `tournamentId` ≠ `active.id` (keadaan antara
   di langkah klaim, di bawah) berbahaya hanya kalau token `H` sudah berlaku di relay; urutan tulis di bawah
   menjaganya.
2. **App 3.11 membaca simpanan 3.10: aman.** `live` tanpa kunci baru = mode sendiri; `liveTrash` tidak ada = `[]`. Tidak ada
   migrasi; tidak ada penulisan saat membuka.
3. **Penonton 3.10** membaca payload live yang sama (R3 tidak berubah, amplop hanya bertambah kunci); host 3.10 di
   relay 3.11 tetap menulis (tanpa `If-Match`, 204).
4. **Co-host dengan PWA 3.10 lama** tidak punya rute `#/co/…`, tidak melapor `app`, jadi `ready` false dan baris
   dialog serah tidak tampil; tidak ada tulisan ke simpanan.

### Hive di web: yang sebenarnya terjadi (hive 2.2.3, backend IndexedDB)

Diperiksa di sumber paket (`storage_backend_js.dart`, `hive_impl.dart`), belum di browser:

- **Tidak ada mode baca saja.** `openBox` tidak punya opsi itu; "baca saja" di spec = `CoHostStore` yang tidak pernah memanggil
  `put`/`delete` sebelum `promote()`. Dijaga test: `CoHostStore` di atas `Box` palsu yang mencatat tulisan (AC-CH3
  memeriksa nol `put`/`delete`, bukan hanya "tidak ada kunci"). Membuka database di origin baru membuat IndexedDB
  `tournament` + object store kosong (metadata, tanpa kunci); tidak perlu dicegah.
- **Box dimuat utuh ke memori saat dibuka** (`initialize` → `getAll`), dan **tidak ada pemberitahuan antar tab**. Tab
  yang membuka Hive pada waktu T melihat isi pada T selamanya (sampai box ditutup dan dibuka lagi); tulisan tab lain
  tidak terlihat. Tiap `put` = satu transaksi IndexedDB per kunci: **tidak ada atomisitas antar kunci**, dan tulis per
  kunci terakhir menang tanpa deteksi. Tidak ada kompaksi di web.
- Akibat untuk co-host dan host di satu browser: (a) U-CH25 (boot: `live.code == KODE`) aman karena dibaca fresh saat
  boot tab itu. (b) **langkah 1 klaim (22.8a: "slot aktif berisi turnamen berjalan") tidak membaca
  snapshot memori tab co-host** (22.6, dba (c)): tab app biasa lain di origin yang sama bisa memulai turnamen setelah tab co-host dibuka,
  dan klaim akan menimpa `active` itu tanpa terdeteksi. `CoHostStore.reopen()` (`close()` + `openBox` baru)
  tepat sebelum langkah 1 dan lagi sebelum langkah 4 (simpan); jendela balapan yang tersisa sebesar waktu antara baca dan tulis
  (milidetik), sama dengan dua tab app biasa sejak 3.10 (S11). (c) Tab app biasa lain yang masih memegang snapshot lama tetap
  bisa menimpa `active`/`live` pada auto-save berikutnya; tidak ada perubahan dari 3.10, dicatat sebagai risiko,
  tidak ada mitigasi yang masuk akal tanpa BroadcastChannel (di luar lingkup).
- **Fallback memori** (`_openStore` gagal: mode privat Firefox, kuota): `TournamentStore.memory()` tidak pernah gagal
  menulis, jadi "tulisan gagal → pulihkan snapshot" (22.8a langkah 4) **tidak pernah menyala**: klaim akan sukses,
  host lama melepas turnamen, dan muat ulang tab menghilangkan turnamennya (nol host). `CoHostStore.canPromote` (22.6, dba (d))
  = box Hive benar terbuka; kalau tidak, klaim dijawab R18 `invalid` (HP lama: "tidak terhubung · belum diserahkan",
  turnamen tetap di host lama), dan `ready` di laporan bendera R14 ikut false supaya baris tidak dipilih.

### Urutan tulis saat klaim serah (22.8a langkah 4–6)

Spec: "simpan dulu, baru R17". Hive web tidak atomik antar kunci (di atas), jadi tiap titik putus harus menghasilkan
keadaan yang boot tahu cara menyelesaikannya. Urutan di bawah = spec 22.8a (dba (a)–(b), diterima); nomor sama dengan spec.

Sebelum langkah 4: langkah 0 (`canPromote` false → R18 `invalid`, tanpa tulisan), langkah 1 (`reopen()`, slot aktif berisi
turnamen berjalan → R18 `active`), langkah 2 (payload amplop lolos 22.5.3 **termasuk batas 22.5.4**, `tournament.id` dan
`gen` sama dengan yang dilihat tab), langkah 3 (token host baru `H` = 32 byte `Random.secure()`). Tidak ada tulisan
ke Hive di langkah 0–3 (AC-CH3).

**Langkah 4 (simpan)**: `reopen()` lagi, cek langkah 1 diulang, lalu `await` berurutan:

| Langkah | Tulis |
|---|---|
| 4.1 | `claimUndo` ← salinan mentah `active`, `lastFinished`, `live` saat ini (satu `put`, atomik; kunci yang tidak ada tidak ditulis) |
| 4.2 | `lastFinished` ← turnamen yang **diakhiri** HP ini di slot aktif (kalau ada; menggantikan turnamen terakhirnya, keputusan 176) |
| 4.3 | `live` ← `{tournamentId, code, token: H, gen, coHosts: amplop − slot sendiri, sentAt: at, claim: true}` |
| 4.4 | `active` ← turnamen dari amplop |

Langkah 5: R17 (`If-Match` + `{tokenHash: SHA-256(H)}`). `200` → `live` tanpa `claim` → hapus `claimUndo` → `promote()`
→ `navigator.storage.persist()` (sekali, hasil diabaikan). `412` amplop → pulihkan lalu ulangi 1–4 dengan payload terbaru.
`400`/`410`/`403`/`401` atau tulisan gagal di 4.1–4.4 → **pulihkan** dari `claimUndo` (tulis ulang `active`,
`lastFinished`, `live` mentah; hapus kunci yang tadinya tidak ada; hapus `claimUndo`). Jaringan/timeout (hasil tidak
diketahui) → Hive dibiarkan; GET berikutnya memutuskan (`gen` sama dan `hostKey` = 8 hex pertama `SHA-256(H)` → lanjut
seperti `200`, selain itu pulihkan).

**Langkah 6 (boot)**, sebelum layar pertama dan sebelum `LiveHostController` memuat `live`, dengan `claimUndo` ada:

| Putus setelah | Keadaan Hive | Boot |
|---|---|---|
| 4.1 | `claimUndo`; sisanya utuh | `live.claim` bukan true → R17 tidak mungkin terkirim → pulihkan |
| 4.2 | + `lastFinished` baru (id kembar dengan `active` lama) | sama → pulihkan |
| 4.3 | + `live.claim`, `token: H`; `active` lama | satu GET (aturan di bawah): `gen` sama dan `hostKey` = kunci `H` → selesaikan (`active` dari amplop, lalu seperti `200`); 404 / `gen` beda / (`hostKey` lain dan `handover` null) → pulihkan; `hostKey` lain dan `handover` ada → **tertunda** |
| 4.4 / R17 terkirim | semua tertulis | GET: cocok → hapus `claim`, hapus `claimUndo`, HP ini host; 404 / `gen` beda / (`hostKey` lain dan `handover` null) → pulihkan; `hostKey` lain dan `handover` ada → **tertunda** |
| R17 `200`, sebelum `claimUndo` dihapus | `live` tanpa `claim` | hapus `claimUndo` (klaim sudah sah), kecuali `claimUndo` basi (aturan (ii) di bawah) |

Aturan pelengkap: (i) GET gagal (tanpa internet) atau **tertunda** (di bawah) → Hive dibiarkan, app memakai keadaan
**baca saja** sampai GET memutuskan ("Klaim tertunda" di bawah); (ii) pemulihan mengembalikan `lastFinished` lama, jadi turnamen terakhir yang tergantikan **tidak hilang**
pada klaim gagal atau terputus; ia hanya benar-benar tergantikan setelah `claimUndo` dihapus pada klaim sukses; (iii)
pemulihan **tidak pernah** menghapus `active` berdasarkan id, hanya lewat `claimUndo`; (iv) `live.claim == true`
**tanpa** `claimUndo` (tidak bisa terjadi lewat urutan ini; hanya simpanan rusak) → `claim` dibuang, sesi `live` dibuang,
turnamen lain tidak disentuh; (v) `LiveHostController` tidak memuat `live` yang `claim: true`.

**Aturan race GET (CH-13, tech-lead 2026-12-13; berlaku di boot dan di langkah 5 "jaringan/timeout")**: `gen` sama dan
`hostKey` = 8 hex `SHA-256(H)` → selesaikan. Pulihkan **hanya kalau** amplop `404`, `gen` beda, atau `hostKey` lain
**dan** `env.handover` null. `hostKey` lain **dan** `handover` masih ada → **tertunda** (jangan pulihkan): R17 yang lambat
bisa sampai di relay setelah GET, relay menerimanya sampai `until` (jam relay) dan menyembunyikan `handover` sesudahnya,
jadi hanya GET tanpa `handover` yang melihat hasil akhir (pola sama dengan GET terakhir host lama, 22.8a langkah 2).
Memulihkan lebih awal membuang token `H` yang sudah berlaku di relay: host lama melepas, tidak ada host (22.13 #35).
Tertunda paling lama ±20 detik sejak R17; sesudahnya GET berikutnya pasti memutuskan.

**Klaim tertunda (CH-13, keputusan dba 2026-12-13)**: `ClaimBoot.pending` = GET gagal (tanpa internet / timeout), amplop
tak terbaca, payload tak lolos 22.5.3, atau tertunda oleh aturan race. Hive **tidak pernah ditulis** selama tertunda, dan
**tidak ada tulisan pengguna yang boleh terjadi** di keadaan itu (menulis ke salinan memori = hilang diam-diam; menulis
ke Hive = bisa ditimpa pemulihan atau penyelesaian, dan hasil klaim belum diketahui). Jadi keadaan tertunda = **baca saja**,
bukan "jalan terus lalu hilang":
1. `finishInterruptedClaim` mengembalikan salinan memori pra-klaim untuk **dibaca** (Beranda, Klasemen, Bagikan turnamen
   terakhir/selesai tetap bisa dibuka) dan menaikkan `claimPendingProvider` (true), membawa `TournamentStore` Hive yang
   asli untuk diperiksa ulang. Native tidak pernah tertunda (`claimUndo` hanya ada di web).
2. **Gerbang tulis = satu tempat**: `claimPendingProvider` true → `TournamentController` menolak (no-op, state tidak
   berubah, `CommitResult.invalid`) semua mutator: `_commit`, `startIfNeeded`, akhiri/arsip (`state = null` +
   `lastFinishedProvider`), `release`, `adoptRemote`/`adoptArchived`, dan `saveLastSettings`. Kontrol yang memicunya
   (Mulai turnamen, Lanjutkan, Mulai dari turnamen terakhir, tombol di Jadwal/Input Skor) **tidak tampil** (pola C10:
   aksi di luar wewenang tidak tampil) sehingga tidak ada penolakan diam-diam yang terlihat. Tanpa teks baru.
3. **Ulangi GET selama sesi**: `ClaimRecovery.finish(storeAsli, fetch)` tiap `SharedSyncController.interval` (10 detik,
   batas tunggu `lastFetchTimeout` 5 detik) dan sekali lagi saat browser memicu `online`, selama tertunda. Hasil
   `pending` → ulangi; `finished` / `restored` / `none` → **boot ulang** (`location.reload()`, bukan `location.replace(href)` yang hanya navigasi fragmen di URL `#/`; hash tetap,
   stub tanpa efek di native). Salinan memori dijamin tidak berubah (gerbang 2), jadi tidak ada cek "sudah diubah?" dan
   tidak ada keadaan campuran: boot ulang memuat Hive yang sudah diputuskan.
4. **Wording baru tidak perlu.** Opsi security (toast "Tidak ada internet · data belum tersimpan") ditolak: tulisan
   dibiarkan terjadi lalu hilang, dan menambah kalimat penjelas. Konsekuensi diterima: HP dengan klaim terputus **dan**
   tanpa internet tidak bisa memulai turnamen sampai online (syarat ganda; klaim sendiri butuh internet beberapa detik
   sebelumnya). Kalau host menganggap itu terlalu keras, usul teks (butuh persetujuan host): tombol Mulai turnamen
   tetap tampil nonaktif berlabel "Menyerahkan…" (teks yang sudah ada, keputusan 172).
5. `_resolveLater` (langkah 5, sesi berjalan) memakai aturan race yang sama dan timer yang sama; ia sudah mengulang tiap
   10 detik dan memromosikan di tempat, jadi tidak perlu boot ulang.

**Kegagalan simpanan saat pemulihan/penyelesaian (security CH-13, diterima dba)**:
(i) tulisan Hive di `ClaimRecovery.finish` gagal (kuota, box mati) → `finishInterruptedClaim` **tidak melempar** sebelum
`runApp`; hasilnya diperlakukan `pending` (baca saja, ulangi sesuai di atas). Aman diulang: `restoreClaimUndo`,
`saveLive`, `saveActive`, `clearClaimUndo` idempoten terhadap tabel langkah 6.
(ii) **`claimUndo` basi** (klaim sah, `clearClaimUndo` gagal, host sudah berjalan lanjut): pulihkan **hanya kalau** `live`
mentah sekarang == `undo.live` **dan** `active` mentah sekarang == `undo.active` (perbandingan String mentah, kunci
tidak ada == tidak ada); selain itu **hapus `claimUndo`** (hasil `finished`). `live == null` saja bukan alasan
memulihkan (host bisa sudah Hentikan live). Pengetatan dba atas usul security: tambahan `active` karena `live` tidak ada
== `undo.live` tidak ada. Sisa yang diterima: `clearClaimUndo` gagal dua kali, `undo.active` dan `undo.live` kosong, lalu
host mengakhiri turnamen dan menghentikan live (keadaan identik dengan 4.1) → `lastFinished` ditimpa isi lama. Pencegah:
`_promote` **mengulang `clearClaimUndo` setelah `promote()`** (store yang sudah dipromosikan menerima tulisan; gagal
ditelan, boot menyelesaikan).
(iii) `active` **ada tetapi tak terbaca** (kunci mentah ada, `decode` null) → `writeClaim` mengembalikan
`ClaimWrite.running` (R18 `active`), Hive tidak disentuh, `claimUndo` tidak ditulis. Tidak ditimpa karena isinya mungkin
turnamen berjalan yang rusak sebagian; host membersihkannya lewat jalur "simpanan rusak" biasa, bukan lewat klaim.

**`persist()`**: `navigator.storage.persist()` dipanggil **hanya setelah klaim berhasil** (R17 `200`, setelah `promote()`),
bukan di jalur lain. Usulan dba "juga saat host biasa mulai turnamen/live" **ditunda** (22.6): mengubah mode sendiri
(Firefox bisa menampilkan izin); dibuka lagi kalau CH-17 menunjukkan penghapusan nyata.

### Slot terakhir digantikan (keputusan 176)

Yang hilang pada klaim **sukses**: turnamen di `lastFinished` HP co-host (digantikan turnamen yang diakhiri HP itu,
atau tetap kalau ia tidak punya turnamen di `active`), sesuai keputusan. Turnamen `active` HP itu harus sudah
diakhiri (R18 `active` menolak yang berjalan), jadi tidak ada turnamen berjalan yang hilang. Yang hilang **tanpa
disengaja** tanpa `claimUndo`: klaim gagal atau terputus setelah langkah 4.2 (turnamen terakhir lama tertimpa, snapshot
memori ikut hilang). Dengan `claimUndo` tidak ada. Yang tetap hilang (diterima, kecil): sesi live turnamen lama HP itu
(token tertimpa, relay menghapus sendiri 3 hari; penonton linknya melihat data terakhir), dan di HP host lama:
turnamen yang diserahkan dihapus dari slotnya (`release`), dan kalau ia ada di `lastFinished`, slot itu kosong
(turnamen terakhir sebelumnya tidak kembali).

### Safari, iOS, mode privat (belum diverifikasi di perangkat; tulis ke tech-infra)

Dari pengetahuan umum WebKit/Chrome, **belum diuji dan tidak bisa dicek tanpa jaringan di sesi ini**; verifikasi sebelum
dijadikan janji ke host:

- **Penghapusan setelah tidak dipakai**: Safari (tab, bukan Layar Utama) dapat menghapus semua penyimpanan situs (IndexedDB
  termasuk) setelah ±7 hari pemakaian Safari tanpa interaksi dengan situs itu (ITP); web app Layar Utama dikecualikan.
  Untuk turnamen yang berlangsung hitungan jam ini tidak berbahaya; berbahaya untuk "turnamen terakhir" dan
  pengaturan terakhir yang dibawa lama, dan itu sudah berlaku sejak 3.10.
- **Layar Utama = wadah penyimpanan terpisah dari Safari di iOS.** Co-host yang diangkat jadi host di tab Safari, lalu
  membuka ikon Layar Utama, tidak melihat turnamen itu. Begitu juga browser dalam-app (WebView WhatsApp/Instagram: wadah
  sendiri, bisa sementara). Risiko terbesar fitur ini untuk data: host baru bekerja di wadah yang tidak diketahui
  penggunanya. Tidak bisa dicegah di sisi data; rekomendasi di bawah.
- **Mode privat**: IndexedDB di Safari privat bekerja tetapi hilang saat tab/sesi privat ditutup; Firefox privat dapat menolak
  membuka → fallback memori (lihat di atas). Keduanya berarti "host baru" kehilangan turnamen saat tab ditutup.
- **Kuota**: payload paling besar ±256 KB (AC-B9) × 3 kunci + `claimUndo`: jauh di bawah batas mana pun.
- `sessionStorage` per tab: dibuang saat tab ditutup (PIN diminta lagi, memang dirancang); iOS memulihkan isinya saat tab
  dipulihkan.

**Rekomendasi untuk tech-infra** (`docs/infra.md`): (1) `navigator.storage.persist()` sekali setelah klaim sukses (sudah
di spec 22.8a; hasilnya diabaikan, tidak ada UI; "juga saat host biasa mulai" ditunda); periksa dukungan dan perilakunya
di iOS 17+ Safari dan Chrome Android, dan catat hasilnya di sini. (2) Uji di perangkat: klaim di Safari tab, Safari
Layar Utama, Chrome Android, dan WebView WhatsApp; setelah klaim, tutup dan buka lagi: turnamen harus ada. (3) Putuskan
dengan PM/host apakah host baru yang membuka dari WebView dalam-app perlu satu baris fakta di toast serah ("Buka di
browser"), karena data di sana tidak terjamin; ini tulisan UI, bukan keputusan dba.

### Test wajib (CH-2, CH-7, CH-13; nama memakai id AC)

- Fixture `live` literal: (a) 3.10 (empat kunci), (b) 3.11 penuh (`coHosts` 2 entri + `takeover` + `claim` + `gen`), (c) kunci
  baru rusak satu per satu (`coHosts: "x"`, `takeover: 1`, `gen` 15 hex / huruf besar / bukan String, entri dengan
  `slot: 0`, slot kembar, 3 entri, `claim: true` dengan token bukan 64 hex) → sesi terbaca
  dengan nilai bawaan per kunci, bukan `null`; (d) tiga kunci lama rusak → `null`. Round trip: sesi mode sendiri `toJson`
  byte-sama dengan fixture 3.10.
- Pembaca 3.10 disimulasikan: `live` 3.11 diberi ke penguraian 4 kunci lama (salin fungsi lama di test) → tidak melempar,
  sesi sama.
- `liveTrash`: tak ada, rusak (bukan JSON, bukan list, entri bentuk salah) → `[]`/entri dibuang; 5 entri → 4 terbaru; gagal
  tulis tidak melempar.
- `CoHostStore` di atas `Box` palsu: nol `put`/`delete` sebelum `promote()`; `canPromote` false pada fallback memori → klaim
  R18 `invalid`, tidak ada tulisan.
- Klaim (CH-13, AC-CH25): putus (lempar `Exception` buatan) setelah tiap langkah 4.1, 4.2, 4.3, 4.4, dan setelah R17 `200` → boot ulang di atas
  `Box` yang sama → keadaan sesuai tabel; `lastFinished` lama kembali pada setiap putus sebelum R17 `200`. Dua tab
  yang berbagi satu "IndexedDB" palsu: tab co-host membuka box, tab lain mulai turnamen, klaim di tab co-host → R18
  `active` (bukan menimpa).
- Cek `gen` sebelum pelepasan: `gen` amplop ≠ `LiveSession.gen` → turnamen tetap di HP ini; `gen` sesi null → lolos.
- Klaim tertunda (CH-13): GET melempar / `hostKey` lain + `handover` ada → `pending`, nol `put`/`delete` di Hive, gerbang tulis
  menolak tiap mutator (state sama, nol tulisan), pemeriksaan ulang `finished`/`restored` → boot ulang dipanggil sekali.
  `hostKey` lain + `handover` null / `gen` beda / 404 → `restored`. `finish` melempar saat tulis (box palsu gagal `put`) →
  `pending`, bukan lempar. `claimUndo` basi: `live`/`active` mentah beda dari `undo` → `claimUndo` dihapus, tidak ada yang
  dipulihkan; sama → dipulihkan. `active` ada tak terbaca → `ClaimWrite.running`, nol tulisan.
- Batas 22.5.4 (CH-15): lihat "Batas ukuran 22.5.4" di bawah (angka di batas `ok`, +1 `null`, `canEncode` sama).
- Fixture skema 2 yang sudah ada tetap lolos tanpa perubahan (tidak ada fixture payload baru).

### Batas ukuran 22.5.4 (CH-0b, diperiksa dba 2026-12-10 terhadap kode di cabang `co-host-3-11`; angka final ditetapkan tech-lead di spec)

Syarat spec: batas = bentuk yang **tidak pernah** ditulis penulis sah mana pun sejak 2.0.0 (`schemaVersion` 2), jadi
`decode` null tidak membuang simpanan sah. Diperiksa per penulis (bukan per riwayat versi saja). Angka di kolom
"Batas final" = spec 22.5.4 (satu validator `TournamentCodec._withinLimits` untuk `decode` dan `canEncode`, konstanta di
`TournamentLimits`); tiap baris di bawah sudah diperiksa terhadap penulisnya.

| Dimensi | Batas final (rusak bila lebih) | Penulis yang mencapainya (file:baris) | Penjaga / catatan |
|---|---|---|---|
| Pemain aktif | > 32 | Setup `setup_peserta_screen.dart:163`, `player_name_parser.dart:55`; `addPlayer` `tournament_controller.dart:208-209`; `reinstatePlayer` `:243-244`; Atur pasangan `pair_draft.dart:162-164` (`players` + `added` ≤ 32, `:76`); Sparing `club_roster.dart:111,124`. Riwayat 20 → 30 (`e789333`) → 32 (`6f760f6`); guard ada sejak commit awal | sudah ada; aman |
| Pemain total | > **128** | Fixed ≤ 32 (`pair_draft.dart:34-76`); Mexicano tidak menambah (`manage_players_sheet.dart:103`); Mixed/Sparing Mixed: `addPlayer` hanya membatasi pemain *aktif* (`:208`), pemain keluar tetap di `players` → tanpa batas struktural | penjaga baru: Tambah pemain/Tambah round mati di 64; validator 2× penjaga |
| Court | > 10 | `konfigurasi_screen.dart:413` (10 sejak commit awal), `addCourt` `tournament_controller.dart:254`; `removeCourt` `:289-292` menghapus dari daftar | sudah ada; aman |
| Match per `roundNumber` | > 16 | dipotong per court `round_robin_generator.dart:207`; Mixed ≤ aktif ÷ 4 `models.dart:1065`; `_placeCourt` `tournament_controller.dart:323-342`; grup `group_stage.dart:149`; gugur ≤ 4 | maksimum nyata 10; aman |
| Nama turnamen, pemain, court, klub | > **1000** unit UTF-16 (`String.length`) | turnamen `konfigurasi_screen.dart:149` di belakang formatter 40 **grapheme** (`:513`; bukan unit UTF-16, jadi `length` > 40 sah); pemain lewat `PlayerNameParser.parse` (`player_name_parser.dart:36-41`; `setup_peserta_screen.dart:88,95,96`, `tournament_controller.dart:196`, `pair_draft.dart:157`) tanpa `maxLength`; court `konfigurasi_screen.dart:652,657`, `manage_courts_sheet.dart:179,322`, `models.dart:995` hanya `trim`; klub ≤ 20 `club_roster.dart:51-57` | penjaga baru `TournamentLimits.clip` di tiap penulis (pemain 100, court 100, turnamen 1000) |
| `bookingDurationMinutes` per court | 0..**525.600** | Konfigurasi jam 1..12 (`konfigurasi_screen.dart:43,436`), Kelola court (`manage_courts_sheet.dart:43,190,332`), Lanjutkan/Tambah round menambah kelipatan 60 (`resume_tournament_sheet.dart:45`, `add_rounds_sheet.dart:55`, `models.dart:960`); selalu ≥ 60 dan kelipatan 60, tidak pernah 0/negatif | tidak tercapai; batas bawah 0 (tidak perlu minimum) |
| `startMinute` per court | 0..**52.560.000** | `elapsedMinutes(now)` = menit sejak `createdAt` (`models.dart:939`), dipakai `:961,996,1016`; turnamen berumur > 1 tahun atau jam HP salah saat dibuat **sah**, karena itu tanpa batas gabungan `startMinute` + booking | `remainingBookingMinutes` dijepit ≤ booking (`models.dart:955`) |
| `matchDurationMinutes` | 1..**1440** (22.5.4, + jepit `roundsLeftPerCourt` ≤ `TournamentConfig.maxRoundNumber` 1000) | satu penulis: `konfigurasi_screen.dart:145,189,223` dari stepper `min: durationStep(5)`, `max: _maxDuration(180)`, `step: 5`, `normalizeTyped: roundDuration` (`:295-301`, `mabar_inputs.dart:153` meng-clamp); sama sejak 2.0.0 (`78267c2:konfigurasi_screen.dart:181-186`, `_maxDuration = 180`). Pengaturan terakhir menolak di luar 5..180 dan bukan kelipatan 5 (`last_settings.dart:154-157`). Default 20/15 (`models.dart:15`). Nilai sah = {5, 10, …, 180} | lihat di bawah |
| `roundNumber` | 1..1000 | sudah ada `tournament_codec.dart:43-48,92` | sudah; aman |

**`matchDurationMinutes` (pertanyaan lanjutan).** Hari ini `decode` menerima `int` apa pun (`tournament_codec.dart:399`).
Akibat nilai jahat: `0` → `~/ 0` melempar di `roundsLeftPerCourt` (`models.dart:1024`, tidak dijaga; `maxRounds` `:606`
dan `group_stage.dart:185` sudah menjaga `<= 0`), jadi sheet Lanjutkan dan Tambah round (`capacityAhead`, `extraRounds`)
crash; negatif membalik hitungan. Durasi 1 + booking 525.600 → `fit` ≈ 525.600 → `RoundPacker`/`extend`
(`round_robin_generator.dart:81`, loop `while (schedule.rounds < fit)`) membuat ratusan ribu round. Rentang sah 5..180 dan
kelipatan 5 tidak pernah tertulis di luar itu sejak 2.0.0, jadi validator boleh memakai rentang lebar tanpa menolak data
sah. Usulan: (1) validator `1..1440` pada `matchDurationMinutes` (bukan kelipatan 5, supaya tidak mengikat ke aturan UI);
tidak perlu minimum `bookingDurationMinutes` (0 aman: sisa 0, tidak ada pembagi). (2) Pembagian 1 menit ke atas
tetap menyisakan jutaan round, jadi **sumber beku harus dijepit di kode**: `roundsLeftPerCourt` (`models.dart:1022-1025`,
satu titik yang dipakai `capacityAhead`, `Fixed extraRounds`, `Sparing extraRounds`) dijepit ≤ `maxRoundNumber` (1000):
round di atas 1000 tidak bisa disimpan juga (`canEncode`), jadi tidak mengubah perilaku sah. (3) Tes: durasi 0, −5, 1441
→ `decode` null; 1 dan 1440 ok; durasi 1 + booking 525.600 → `extraRounds` selesai < 1 detik dan ≤ 1000 round.

**Batas tambahan (review security CH-15, syarat #3; diperiksa dba 2026-12-13).** Nomor baris di bagian ini dan tabel
di atas = commit `20f2433` (sebelum CH-1/CH-15 menggeser baris di `tournament_controller.dart`, `models.dart`,
`manage_*_sheet.dart`). Semua usulan di bawah **tidak menolak data sah** sejak 2.0.0 dan dipasang di validator yang sama
(`decode` + `canEncode`).

| # | Dimensi | Usulan batas rusak | Penulis dan bukti | Hasil |
|---|---|---|---|---|
| 1 | `config.fixedPairs` (bila tidak null) | jumlah > `players.length ÷ 2` (dan > 64 sebagai jaring); anggota tidak unik; anggota tidak ada di `players`; `id` pasangan kembar | Acak: `PairGenerator.fromOrder` memartisi pemain (`pair_generator.dart:45-54`); manual: hanya pemain **belum berpasangan** yang bisa diketuk (`pair_setup_screen.dart:86-103`, `PairGenerator.manual` `pair_generator.dart:38`); Atur pasangan: `PairDraft.pair` hanya dari `unpaired` (`pair_draft.dart:127-146`), pemain pengganti masuk `config.players` lebih dulu (`tournament_controller.dart:503-508`), pasangan lama yang dipisah kembali ke `unpaired` (`:104-114`); jumlah pasangan ≤ 16 karena `playerCount` ≤ 32 (`pair_draft.dart:76,162-164`); Sparing: sama + sesama klub (`tournament_codec.dart:_isValidSparing`); Grup + Gugur sudah diperiksa GR9/GR6 (`tournament_codec.dart:195-206`). Mixed/Mexicano tidak menulis `fixedPairs` (`models.dart:551`) | **Aman**; maks nyata 16 pasangan |
| 2a | `MatchGame.sets` | `length` > 5 atau sisi di luar 0..999 | satu-satunya penulis `submitScore(match.id, [score])` (`score_input_screen.dart:75`, `tournament_controller.dart:354`); `ScoreEntry` memagari tiap sisi ≤ `format.maxPerSide` = target (`score_entry.dart:94-110`) dan `ScoreRules.judge` menolak di luar target; target ≤ 99 (Americano); WO/Kosongkan/Hapus WO/tukar pemain/bagan hanya membawa `sets` lama atau `[]` (`models.dart:486-503`, `player_swap.dart:71`, `knockout_bracket.dart:363`). Hanya 0 atau 1 `SetScore` sejak 2.0.0 (`data.md` baris 14: format per set dihapus) | **Aman**; nyata: panjang ≤ 1, sisi ≤ 99 |
| 2b | `config.format` | `!format.isValid` | tiga jalur: stepper `min: method.minTarget`/`max: method.maxTarget` (`konfigurasi_screen.dart:170,289`), `ScoreFormat(m, m.defaultTarget)` (`:276`), `forMexicano` (Americano 21 atau N sah, `models.dart:forMexicano`), pengaturan terakhir yang menolak `!isValid` (`last_settings.dart:136,156`). Rentang 2..9 / 1..15 / 2..99 tidak berubah sejak `1ffd12c` (2026-10-21, sebelum 2.0.0) | **Aman** |
| 2c | Format babak gugur | `!isValidKnockout` | sudah GR8 di `_isValidGroupKnockout`; penulis `setPlayoffFormat` dan Konfigurasi (`playoff_format_sheet.dart:127,151`, `konfigurasi_screen.dart:379,394`) lewat stepper bermetode sama; `forKnockout` menaikkan N genap | **Aman**, sudah ada |
| 3 | `Court.colorIndex` | di luar 0..9 | palet 10 warna (`mabar_theme.dart:67`, sejak 2.0.0 `78267c2`); penulis: `index % palette.length` (`konfigurasi_screen.dart:111`, `manage_courts_sheet.dart:102`), `CourtColorGrid` mengiterasi palet (`config_pickers.dart:184`), pengaturan terakhir `_maxColor = 9` (`last_settings.dart:29,165`) | **Aman**; indeks dibaca langsung `courtPalette[i]` (`schedule_match_row.dart:99`, dll), jadi di luar rentang = crash render |
| 4 | `Tournament.createdAt` | tahun di luar **1969..9999** (`createdAt.year`) | satu penulis: `clockProvider()` = jam HP (`tournament_controller.dart:105`). Lantai 1969, bukan 2000: HP dengan RTC mati/direset memberi 1970 (waktu lokal di zona negatif jatuh di 1969) dan itu data sah yang tetap harus terbaca. Dengan lantai itu `elapsedMinutes` ≤ ±30 juta < batas `startMinute` 52.560.000 dan `createdAt.add(Duration(minutes: startMinute))` (`manage_courts_sheet.dart:33-34,108`) tetap di bawah tahun 10.100 | **Aman** dengan lantai 1969 (usulan 2000 **tidak aman** untuk jam HP yang direset); atas 9999 aman |
| 5 | Urutan `matches` | `roundNumber` tidak naik (non-decreasing) menurut urutan list | `roundCount = matches.last.roundNumber` (`models.dart:841`, `round_robin_generator.dart:14`, `sparing_fixed_generator.dart:16`). Semua penulis menambah di **ujung** round terbesar atau memetakan di tempat: Buat round Mixed/Mexicano append (`tournament_controller.dart:159-162`); Batalkan round menyaring round terakhir (`:172-180`); Kelola court `_placeCourt` append match round terakhir (`:332-341`, `endless_round_generator.dart:536` `roundNumber: n`); hapus court menyaring (`:293-306`); Tambah round Fixed/Sparing append dengan `firstRound = roundCount + 1` (`round_robin_generator.dart:116`, `:535-545`); fase grup diurut `placed.sort` (`group_stage.dart:145`); bagan: `layout` round naik (`knockout_bracket.dart:244-274`) dan `build` menambah di ujung setelah `lastGroupRound` (`tournament_controller.dart:426-429`, GR menuntut `roundNumber > lastGroupRound`); `relayout` = match grup lalu gugur dari `layout` (`playoff_format.dart:76-96`); `resolve` memetakan di tempat (`knockout_bracket.dart:442-467`); tukar pemain, skor, WO, Kosongkan, Lanjutkan memetakan di tempat (`player_swap.dart`, `_updateMatch`, `resume`). Round-robin awal lewat `RoundPacker` menaikkan round (`round_robin_generator.dart:200-222`) | **Aman**: urut naik (boleh sama) selalu; di dalam satu round urutan `matchNumberInRound` tidak disyaratkan |

Usulan final untuk spec 22.5.4 (tambahan baris, tech-lead yang mengubah spec): (1) `fixedPairs` non-null: `2 × pairs ≤ players` dan
anggota unik dan semua di `players` dan `id` pasangan unik; (2) `sets.length ≤ 5`, tiap sisi 0..999, `config.format.isValid`;
(3) `colorIndex` 0..9; (4) `createdAt.year` 1969..9999; (5) `matches` urut `roundNumber` tidak turun. Test: tiap baris di batas
`ok` dan batas + 1 `null` untuk `decode` dan `canEncode`; fixture skema 2 yang ada tetap lolos; sisi 99 Americano, `fixedPairs`
16 pasangan dan `createdAt` 1970-01-01 `ok`. Tidak ada simpanan sah yang tertolak, jadi tidak ada tambahan risiko residu.

**Risiko residu (diterima tech-lead, keputusan 2026-12-10)**: simpanan ≤ 3.10 dengan > 128 pemain total (> 96 kali
keluar + tambah dalam satu turnamen) atau nama > 1000 unit (paragraf tempel satu baris; nama turnamen 40 grapheme dengan
tanda gabung/ZWJ buatan) **tidak terbaca lagi** (`decode` null, turnamen itu hilang, bukan crash). Nama yang terlalu
panjang ditolak, bukan dipotong: `decode` tidak mengubah data. Tidak memerlukan keputusan host.

Yang **tidak** terbatas oleh tabel (risiko residu, bukan penolakan): jumlah total match (≤ 1000 round × ≤ 10 = 10.000,
dan payload relay ≤ 256 KB), jumlah entri `resting`/`bye`, panjang id (tidak dipakai UI).

Test CH-15 dari temuan ini: nama turnamen 40 grapheme emoji (mis. 40 × 👨🏻‍👩🏻‍👧🏻‍👦🏻 = 760 unit, 40 × 🏴󠁧󠁢󠁥󠁮󠁧󠁿 = 560)
`decode` ok; nama 1000 unit ok / 1001 null (pemain, court, klub, turnamen); Lanjutkan pada turnamen berumur 2 tahun (jam
diinjeksi) lolos `canEncode`; total 128 ok / 129 null; booking 525.600 ok / 525.601 null; `startMinute` 52.560.000 ok /
+1 null; `clip` tidak membelah pasangan surrogate.

### Risiko

- Batas 22.5.4: risiko residu di "Batas ukuran 22.5.4" (> 128 pemain total atau nama > 1000 unit di simpanan ≤ 3.10 tidak
  terbaca lagi). Penulis baru yang melewati batas membuat semua simpan gagal diam-diam (`canEncode`): setiap penulis nama
  wajib lewat `TournamentLimits.clip`.
- Tanpa atomisitas antar kunci di Hive web, dan tanpa `claimUndo`, putus di tengah klaim bisa menghilangkan turnamen
  terakhir lama atau (urutan salah) membuat dua HP merasa host; mitigasi di atas.
- Snapshot Hive per tab basi (sebelumnya sudah ada di dua tab app biasa); jalur klaim wajib membaca fresh.
- Fallback memori membuat "tulisan gagal" tak terdeteksi → turnamen tak tersimpan di host baru; `canPromote`.
- Penyimpanan Safari/Layar Utama/WebView di atas; belum diverifikasi.
- Token `liveTrash` ada di Hive polos (setara token `live` yang sudah ada); tidak ada rahasia co-host di simpanan.

## Auto-save & resume

- Auto-save-nya satu `listenSelf` di `TournamentController.build()`. Semua mutasi controller berakhir di `state =`,
  jadi tidak ada call site yang bisa lupa menyimpan.
- Resume: `build()` mengembalikan `_store.loadActive()`. Kartu "Lanjutkan turnamen" di Home adalah satu-satunya jalan
  masuknya, dan dia mengoper `active.config` apa adanya karena `startIfNeeded` membandingkan config dengan `identical`
  — kalau config-nya disalin, jadwalnya akan diregenerate. Karena menambah pemain mengganti `state.config`, controller
  juga mengingat `_startedFrom` (config awal yang masih dipegang layar Konfigurasi di belakang jadwal); dua-duanya
  dianggap turnamen yang sama.
- `close()` (tombol "Selesai" di layar Share) memindahkan turnamen ke slot `lastFinished`, tidak menghapusnya, sesuai
  PRD. Future-nya dikembalikan supaya test bisa menunggu tulisannya.
- Belum ikut disimpan: `rankingMethodProvider` — setelah resume, metode peringkat kembali ke default Total Point.

## Lanjutkan Turnamen (Mixed saja)

Fixed sengaja tidak — keputusan host. `TournamentController.resume` + sheet
`features/schedule/mixed/resume_tournament_sheet.dart`, tes di `test/services/resume_tournament_test.dart`.

- Muncul kalau `ActiveTournament.canResume(now)` (sudah "Akhiri" atau waktu booking semua court habis) di layar Jadwal,
  dan dari kartu "Turnamen terakhir" di Beranda untuk slot `lastFinished` (`lastFinishedProvider`, diset sinkron oleh
  `close()` supaya Beranda tidak menunggu tulisan ke device).
- Jam ditambah **per court** karena sering cuma sebagian court yang bisa diperpanjang, dan dihitung dari sekarang:
  `max(ujung booking, sekarang) + tambahan` (`ActiveTournament.extendedBy`; court yang habis dipesan ulang,
  `startMinute` = sekarang) — court yang waktunya sudah lama habis tetap dapat jam penuh.
- Match `cancelled` (hanya dibuat oleh "Akhiri") kembali `pending`.
- Estimasi di sheet = `ActiveTournament.capacityAhead` dalam **jumlah match** (bukan round: round jalan selama masih ada
  satu court, jadi cuma mengikuti court terpanjang dan tambahan di court lain tidak kelihatan).

## Slot aktif

- Slot aktif cuma satu, jadi memilih jenis permainan di Home saat ada turnamen berjalan memunculkan konfirmasi dulu
  ("Buang & Mulai Baru").
- Turnamen di slot aktif yang sudah **diakhiri** (belum "Selesai") bukan turnamen berjalan: Beranda menampilkannya
  sebagai turnamen terakhir (baris riwayat Mixed, 01c), dan Mulai turnamen memanggil `close()` dulu tanpa dialog
  (keputusan host 2026-10-25).
