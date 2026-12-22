# Komponen

> Dihasilkan `tool/hifi_extract.py`. Aturan CSS disalin apa adanya dari hi-fi; itu ukuran yang harus dicapai.
> Nama widget adalah usulan untuk fondasi. Penjelasan desain tiap komponen ada di bagian "Komponen" hi-fi.

## `MabarAppBar`

Judul rata kiri + subjudul fakta, tombol kembali, aksi kanan.

Kelas hi-fi: `.appbar`, `.large-title`  
Dipakai di frame: 02a, 02b, 02c, 02d, 02e, 03a, 03ats, 03b, 03c, 03d, 03e, 03f, 03g, 03h, 03i, 03j, 03k, 03l, 03m, 03n, 03o, 03p, 03q, 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04h, 04i, 04j, 06a, 06b, 06c, 06d, 06e, 06v, 06w, 06x, 06y, 06z, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 07a, 07b, 07c, 07d, 07e, 07f, 07g, 07h, 07i, 07j, 07k, 07l, 07m, 07n, 07o, 07p, 07q, 07r, 07s, 07t, 07u, 07v, 07w, 07x, 07y, 09a, 09b, 09c, 09d, 09e, 09f, 09g, 09h, 09i, 09j, 09k, 09l, 09m, 10a, 10b, 10c, 10d, 10e, 11a, 11b, 11c, 11e, 11h, 11i, 11n, 11r, 11q, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12j, 12k, 12l, 12m, 12n, 12o, 12p, 12q, 12r, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 13h, 13i, 13j, 13k, 13l, 13m, 13n, 13o, 13p, 13q, 13s, 13u, 14a, 14b, 14c, 14d, 14e, 14f, 14g, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14o, 14p, 14s, 14t, 14u, 14q, 14r, 14v, 14w, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15q, 15r, 15s, 15t, 15u, 15v, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17r, 17s, 17t, 18a, 18b, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 19m, 19n, 19o, 19p, 19q, 19r, 19s, 19t, 19u, 19v, 19w, 19x, 19y, 20a, 20b, 20c, 20d, 20e, 20f, 20g, 20h, 20i, 20j, 20k, 20l, 20m, 20n, 20o, 20p, 20q, 20r, 20s, 21a, 21b, 21c, 21d, 21e, 21f, 21g, 21h, 21i, 21j, 21k, 21l, 21m, 21n, 21o, 21p, 21q, 21r, 21s, 21t, 21u, 21v, 21w, 21x, 21y, 21z, 22a, 22b, 22c, 22d, 22e, 22f, 22g, 22h, 22i, 22j, 22k, 22l, 22p, 23a, 23b, 23c, 23d, 23e, 23f, 23g, 23h, 23i, 23j, 23k, 23l, 23m, 23n, 23o, 23p, 23q, 23r, 23s, 23t, 23u, 23v, 23w, 24a, 24b, 24c, 24d, 24e, 24f, 24g, 24h, 24i, 24j, 24k, 24l, 24m, 24n, 24p, 24q, 24r, 24s, 24t, 24u, 24v, 24w, 24x, 24y, 24z, 24aa, 24ab, 24ac, 24ad, 24ae, 24af, 24ag, 24ah, 24ai, 24aj, 24ak, 24al, 24am, 24an, 24ao, 24ap, 24aq, 24ar, 24as, 24at, 24au, 24av, 24ba, 24bb, 24bc, 24be

```css
.appbar { display: flex; align-items: center; gap: 6px; padding: 54px 12px 12px 6px; }
.appbar .t { flex: 1; min-width: 0; }
.appbar h1 { margin: 0; font-size: 22px; font-weight: 800; font-stretch: 95%; line-height: 1.15; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.appbar .t p { font-size: 13px; color: var(--ink-3); margin-top: 2px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.appbar.no-back { padding-left: 16px; }
.appbar.scrolled { box-shadow: 0 1px 0 var(--line); position: relative; z-index: 1; }
.large-title { padding: 54px 16px 4px; }
.large-title h1 { margin: 0; font-size: 30px; font-weight: 800; font-stretch: 95%; line-height: 1.1; }
.appbar.ts13 h1 { font-size: 28.6px; }
.appbar.ts13 .t p { font-size: 16.9px; }
```

## `MabarButton`

Varian primary · ball · secondary · danger · ghost · wait · off · sm.

Kelas hi-fi: `.btn`  
Dipakai di frame: 01a, 01b, 01c, 01d, 01e, 01f, 01h, 01i, 02a, 02b, 02c, 02d, 02e, 03a, 03ats, 03b, 03c, 03d, 03e, 03f, 03g, 03h, 03i, 03j, 03k, 03l, 03m, 03n, 03o, 03p, 03q, 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04h, 04i, 04j, 06a, 06b, 06c, 06d, 06e, 06v, 06w, 06x, 06y, 06z, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 07a, 07b, 07c, 07d, 07e, 07f, 07g, 07h, 07i, 07j, 07k, 07l, 07m, 07n, 07o, 07p, 07q, 07r, 07s, 07t, 07u, 07v, 07w, 07x, 07y, 09a, 09b, 09c, 09d, 09e, 09f, 09g, 09h, 09i, 09j, 09k, 09l, 09m, 11a, 11b, 11c, 11e, 11h, 11i, 11n, 11r, 11q, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12l, 12m, 12n, 12p, 12q, 12r, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 13h, 13i, 13j, 13k, 13l, 13m, 13n, 13o, 13p, 13q, 13s, 13u, 14a, 14b, 14c, 14d, 14e, 14f, 14g, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14o, 14p, 14s, 14t, 14u, 14q, 14r, 14x, 14y, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15q, 15r, 15s, 15t, 15w, 15x, 15y, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17r, 17s, 17t, 18a, 18b, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 19m, 19n, 19o, 19p, 19q, 19r, 19s, 19t, 19u, 19v, 19w, 19x, 19y, 20a, 20b, 20c, 20d, 20e, 20f, 20g, 20h, 20i, 20j, 20k, 20l, 20m, 20n, 20o, 20p, 20q, 20r, 20s, 21a, 21b, 21c, 21d, 21e, 21f, 21g, 21h, 21i, 21j, 21k, 21l, 21m, 21n, 21o, 21p, 21q, 21r, 21s, 21t, 21u, 21v, 21w, 21x, 21y, 21z, 22a, 22b, 22c, 22d, 22e, 22f, 22g, 22h, 22i, 22l, 22p, 22s, 22t, 22u, 23a, 23b, 23c, 23d, 23e, 23f, 23g, 23h, 23i, 23j, 23k, 23l, 23m, 23n, 23o, 23p, 23q, 23r, 23s, 23t, 23u, 23v, 23w, 24a, 24b, 24c, 24d, 24e, 24f, 24g, 24h, 24i, 24j, 24k, 24l, 24m, 24n, 24o, 24p, 24q, 24r, 24s, 24t, 24u, 24v, 24w, 24x, 24y, 24z, 24aa, 24ab, 24ac, 24ad, 24ae, 24af, 24ag, 24ah, 24ai, 24aj, 24ao, 24ap, 24aq, 24ar, 24as, 24at, 24au, 24av, 24aw, 24ax, 24ay, 24az, 24ba, 24bb, 24bc, 24bd, 24be, 24bf

```css
.btn { height: 52px; min-height: 52px; border-radius: 12px; padding: 0 20px; font: 700 16px/1 var(--f); display: flex; align-items: center; justify-content: center; gap: 8px; border: 0; flex: 1; min-width: 0; white-space: nowrap; }
.btn .meta { font-weight: 500; opacity: .62; }
.btn-wait .meta { opacity: 1; }
.btn-primary { background: var(--ink); color: #fff; }
.btn-ball { background: var(--ball); color: var(--ink); }
.btn-secondary { background: var(--card); color: var(--ink); box-shadow: inset 0 0 0 1.5px var(--line); }
.btn-danger { background: var(--clay); color: #fff; }
.btn-ghost { background: transparent; color: var(--court); }
.btn-wait { background: transparent; color: var(--ink-3); border: 1.5px dashed #BFCAD3; }
.btn-off { background: var(--fill); color: var(--faint); }
.btn-secondary.danger { color: var(--clay); }
.btn-sm { height: 40px; min-height: 40px; font-size: 14px; padding: 0 14px; border-radius: 10px; flex: none; }
.actionbar.col > .btn { flex: none; }
.liveblock .btn { flex: none; height: 46px; min-height: 46px; }
.body.ts13 .btn-sm { font-size: 18.2px; height: auto; }
.actionbar.ts13 .btn { font-size: 20.8px; }
.actionbar.ts13 .btn.two { height: auto; flex-direction: column; gap: 4px; padding: 8px 16px; line-height: 1.15; }
```

## `MabarTextButton`

Aksi teks 44 pt, biru court / clay.

Kelas hi-fi: `.txtbtn`  
Dipakai di frame: 01h, 02a, 02b, 02c, 02d, 02e, 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04i, 04j, 06e, 06j, 08h, 07a, 07b, 07c, 07d, 07e, 07f, 07g, 07h, 07i, 07j, 07k, 07l, 07m, 07n, 07o, 07p, 07q, 07r, 07s, 07t, 07u, 07v, 07w, 07x, 07y, 12b, 12c, 12d, 12e, 12q, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 14a, 14b, 14c, 14d, 14e, 14k, 14o, 14q, 14r, 14y, 15c, 15h, 15q, 15r, 15y, 16e, 17i, 19m, 19n, 19o, 19p, 19q, 19u, 19y, 20g, 20k, 20o, 20r, 21g, 21h, 21k, 21l, 21m, 21n, 21z, 22u, 23d, 23g, 24b, 24c, 24i, 24j, 24k, 24l, 24n, 24o, 24s, 24y, 24ab, 24ae, 24aj, 24ap, 24ar, 24at, 24aw, 24ax, 24ay, 24az, 24ba

```css
.txtbtn { display: inline-flex; align-items: center; justify-content: center; gap: 6px; height: 44px; padding: 0 10px; font: 700 15px/1 var(--f); color: var(--court); background: none; border: 0; flex: none; white-space: nowrap; }
.txtbtn.danger { color: var(--clay); }
.dactions .txtbtn { color: var(--ink-2); }
.dactions .txtbtn.go { color: var(--court); }
.dactions .txtbtn.danger { color: var(--clay); }
.ghead .txtbtn { margin-right: -6px; }
.txtbtn.off { color: var(--faint); }
```

## `MabarIconButton`

Tombol ikon 44 pt (52 di action bar), opsional angka kecil.

Kelas hi-fi: `.icbtn`  
Dipakai di frame: 02a, 02b, 02c, 02d, 02e, 03a, 03ats, 03b, 03c, 03d, 03e, 03f, 03g, 03h, 03i, 03j, 03k, 03l, 03m, 03n, 03o, 03p, 03q, 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04h, 04i, 04j, 06a, 06b, 06c, 06d, 06e, 06v, 06w, 06x, 06y, 06z, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 07a, 07b, 07c, 07d, 07e, 07f, 07g, 07h, 07i, 07j, 07k, 07l, 07m, 07n, 07o, 07p, 07q, 07r, 07s, 07t, 07u, 07v, 07w, 07x, 07y, 09a, 09b, 09c, 09d, 09e, 09f, 09g, 09h, 09i, 09j, 09k, 09l, 09m, 10a, 10b, 10c, 10d, 10e, 11a, 11b, 11c, 11e, 11h, 11i, 11n, 11r, 11q, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12j, 12k, 12q, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 13h, 13i, 13j, 13k, 13l, 13m, 13n, 13o, 13p, 13q, 13s, 13u, 14a, 14b, 14c, 14d, 14e, 14f, 14g, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14o, 14p, 14s, 14t, 14u, 14q, 14r, 14v, 14w, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15q, 15r, 15s, 15t, 15u, 15v, 15z1, 15z2, 15z3, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17r, 17s, 17t, 18a, 18b, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 19m, 19n, 19o, 19p, 19q, 19r, 19s, 19t, 19u, 19v, 19w, 19x, 19y, 20a, 20b, 20c, 20d, 20e, 20f, 20g, 20h, 20i, 20j, 20k, 20l, 20m, 20n, 20o, 20p, 20q, 20r, 20s, 21a, 21b, 21c, 21d, 21e, 21f, 21g, 21h, 21i, 21j, 21k, 21l, 21m, 21n, 21o, 21p, 21q, 21r, 21s, 21t, 21u, 21v, 21w, 21x, 21y, 21z, 22a, 22b, 22c, 22d, 22e, 22f, 22g, 22h, 22i, 22j, 22k, 22l, 22p, 23a, 23b, 23c, 23d, 23e, 23f, 23g, 23h, 23i, 23j, 23k, 23l, 23m, 23n, 23o, 23p, 23q, 23r, 23s, 23t, 23u, 23v, 23w, 24a, 24b, 24c, 24d, 24e, 24f, 24g, 24h, 24i, 24j, 24k, 24l, 24m, 24n, 24p, 24q, 24r, 24s, 24t, 24u, 24v, 24w, 24x, 24y, 24z, 24aa, 24ab, 24ac, 24ad, 24ae, 24af, 24ah, 24aj, 24ap, 24aq, 24ar, 24as, 24at, 24au, 24av, 24ba, 24bb, 24bc, 24be

```css
.icbtn { width: 44px; height: 44px; border-radius: 12px; display: grid; place-items: center; color: var(--ink-2); background: transparent; border: 0; padding: 0; position: relative; flex: none; }
.icbtn.solid { background: var(--card); width: 52px; height: 52px; }
.icbtn .count { position: absolute; top: 5px; right: 6px; font-size: 11px; font-weight: 800; font-stretch: 80%; color: var(--ink-3); }
.actionbar.ts13 .icbtn .count { font-size: 14.3px; top: 2px; right: 3px; }
```

## `MabarRowAction`

Aksi di ujung baris daftar, 36 pt, area sentuh 44.

Kelas hi-fi: `.rowact`  
Dipakai di frame: 04f, 04g, 04j, 08a, 08b, 14o, 15l, 15m, 15z1, 15z2, 15z3, 16f, 16g

```css
.rowact { display: inline-flex; align-items: center; justify-content: center; height: 36px; padding: 0 14px; border-radius: 9px; background: var(--card); box-shadow: inset 0 0 0 1px var(--line); font: 600 14px/1 var(--f); color: var(--ink-2); flex: none; white-space: nowrap; }
.rowact.go { color: var(--court); }
.rowact.off { color: #B3BEC8; background: transparent; }
```

## `MabarActionBar`

Bilah tombol menempel di bawah, garis tipis di atas, safe area 34.

Kelas hi-fi: `.actionbar`  
Dipakai di frame: 02a, 02b, 02c, 02d, 02e, 03a, 03ats, 03b, 03c, 03d, 03e, 03f, 03g, 03h, 03i, 03j, 03k, 03l, 03m, 03n, 03o, 03p, 03q, 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04h, 04i, 04j, 06a, 06b, 06c, 06d, 06e, 06v, 06w, 06x, 06y, 06z, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 09a, 09b, 09c, 09d, 09e, 09f, 09g, 09h, 09i, 09j, 09k, 09l, 09m, 11a, 11b, 11c, 11e, 11h, 11i, 11n, 11r, 11q, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12l, 12m, 12q, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 13h, 13i, 13j, 13k, 13l, 13m, 13n, 13o, 13p, 13q, 13s, 13u, 14a, 14b, 14c, 14d, 14e, 14f, 14g, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14o, 14p, 14s, 14t, 14u, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15s, 15t, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17r, 17s, 17t, 18a, 18b, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 19m, 19n, 19o, 19p, 19q, 19r, 19s, 19t, 19u, 19v, 19w, 19x, 19y, 20a, 20b, 20c, 20d, 20e, 20f, 20g, 20h, 20i, 20j, 20k, 20l, 20m, 20n, 20o, 20p, 20q, 20r, 20s, 21a, 21b, 21c, 21d, 21e, 21f, 21i, 21j, 21o, 21p, 21q, 21r, 21s, 21t, 21u, 21v, 21w, 21x, 21y, 21z, 22a, 22b, 22c, 22d, 22e, 22f, 22g, 22h, 22i, 22l, 22p, 23a, 23b, 23c, 23d, 23e, 23f, 23g, 23h, 23i, 23j, 23k, 23l, 23m, 23n, 23o, 23p, 23q, 23r, 23s, 23t, 23u, 23v, 23w, 24a, 24b, 24c, 24d, 24e, 24f, 24g, 24h, 24i, 24j, 24k, 24l, 24m, 24n, 24p, 24q, 24r, 24t, 24u, 24v, 24w, 24x, 24z, 24aa, 24ac, 24ad, 24ae, 24af, 24ag, 24ah, 24ai, 24ao, 24ap, 24aq, 24ar, 24as, 24at, 24au, 24av, 24ba, 24bb, 24bc, 24be

```css
.actionbar { margin-top: auto; padding: 12px 16px 34px; display: flex; gap: 10px; background: var(--paper); border-top: 1px solid var(--line); flex: none; }
.actionbar.col { flex-direction: column; }
.actionbar.col > .btn { flex: none; }
.actionbar .row2 { display: flex; gap: 10px; }
.actionbar.ts13 { align-items: center; }
.actionbar.ts13 .icbtn .count { font-size: 14.3px; top: 2px; right: 3px; }
.actionbar.ts13 .btn { font-size: 20.8px; }
.actionbar.ts13 .btn.two { height: auto; flex-direction: column; gap: 4px; padding: 8px 16px; line-height: 1.15; }
```

## `MabarGroup / MabarRow`

Daftar bergaya pengaturan + label dan catatan grup.

Kelas hi-fi: `.group`, `.row`, `.glabel`, `.gnote`  
Dipakai di frame: 01a, 01b, 01c, 01i, 02b, 02c, 02d, 03a, 03ats, 03b, 03c, 03d, 03e, 03f, 03g, 03h, 03i, 03j, 03k, 03l, 03m, 03n, 03o, 03p, 03q, 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04h, 04i, 04j, 06a, 06b, 06c, 06d, 06e, 06w, 06x, 06y, 06z, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 07j, 07t, 07u, 07v, 07y, 10a, 10b, 10c, 10d, 10e, 11a, 11b, 11c, 11e, 11h, 11i, 11n, 11r, 11q, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12k, 12l, 12m, 12q, 13b, 13c, 13d, 13e, 13f, 13g, 13h, 13i, 13j, 13k, 13l, 13m, 13n, 13o, 13p, 13q, 13s, 13u, 14a, 14b, 14c, 14d, 14e, 14f, 14g, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14o, 14p, 14s, 14t, 14u, 14r, 14v, 14w, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15r, 15s, 15t, 15u, 15v, 15x, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17s, 17t, 18a, 18b, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 19m, 19n, 19o, 19p, 19q, 19r, 19s, 19t, 19u, 19v, 19w, 19x, 19y, 20d, 20f, 20h, 20n, 20s, 21n, 22b, 22j, 22k, 22l, 22p, 23a, 23c, 23e, 23f, 23j, 23n, 23o, 23p, 23q, 23r, 24f, 24i, 24j, 24k, 24l, 24n, 24r, 24ae, 24ap, 24ar, 24aw, 24ax, 24ay, 24az

```css
.glabel { font-size: 13px; font-weight: 700; color: var(--ink-3); padding: 0 4px; margin-bottom: -8px; }
.gnote { font-size: 13px; color: var(--ink-3); padding: 0 4px; margin-top: -8px; }
.gnote.err { color: var(--clay); }
.group { background: var(--card); border-radius: 12px; overflow: hidden; flex: none; }
.row { display: flex; align-items: center; gap: 12px; min-height: 52px; padding: 0 16px; border-top: 1px solid var(--line); font-size: 16px; }
.row:first-child { border-top: 0; }
.row > .grow { flex: 1; min-width: 0; }
.row .sub { display: block; font-size: 13px; color: var(--ink-3); }
.row .val { color: var(--ink-3); }
.row .chev { color: var(--faint); }
.row.pad { padding-block: 12px; }
.row.stack { flex-direction: column; align-items: stretch; gap: 8px; padding-block: 12px; }
.row.link { color: var(--court); font-weight: 700; }
.row.danger { color: var(--clay); font-weight: 600; }
.sheet .group { background: var(--paper); }
.dialog .glabel { margin: 6px 0 -2px; padding: 0; }
.homepanel .group { background: var(--paper); }
.row .clay { color: var(--clay); }
.ghead .glabel, .ghead .gnote { padding: 0; margin: 0; }
.clubblock .gnote { margin-top: -2px; }
.row .lkr { color: var(--faint); flex: none; }
.body.ts13 .glabel { font-size: 16.9px; }
.body.ts13 .row { font-size: 20.8px; }
```

## `MabarGroupHeader`

Label grup dengan satu aksi teks atau tag di ujungnya.

Kelas hi-fi: `.ghead`  
Dipakai di frame: 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04i, 04j, 06a, 06b, 06c, 06d, 06e, 06y, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12l, 12m, 12q, 13k, 13l, 13m, 14a, 14b, 14c, 14d, 14e, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14o, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17s, 17t, 19m, 19n, 19o, 19p, 19q, 19u

```css
.rest .ghead { margin: 0; }
.ghead { display: flex; align-items: center; justify-content: space-between; gap: 12px; height: 18px; margin-bottom: -8px; padding-left: 4px; flex: none; }
.ghead .glabel, .ghead .gnote { padding: 0; margin: 0; }
.ghead .txtbtn { margin-right: -6px; }
.ghead.below { margin: -8px 0 0; }
.body.ts13 .ghead { height: auto; min-height: 18px; }
```

## `MabarSegmented`

Pilihan segmented.

Kelas hi-fi: `.seg`, `.seg-wrap`  
Dipakai di frame: 02a, 02b, 02c, 02d, 02e, 03d, 03f, 03m, 03p, 04a, 04b, 04c, 04d, 04e, 04i, 09a, 09b, 09c, 09d, 09e, 09f, 09g, 09h, 09i, 09j, 09k, 09l, 09m, 11a, 11b, 11c, 11e, 11h, 11i, 11n, 11r, 11q, 12j, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 13n, 13o, 13p, 13q, 13s, 13u, 14a, 14b, 14c, 14d, 14e, 14p, 14s, 14t, 14u, 15s, 15t, 18a, 18b, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 19m, 19n, 19o, 19p, 19q, 19r, 19s, 19t, 19u, 19v, 19w, 19x, 19y, 22a, 22b, 22c, 22d, 22e, 22f, 22g, 22h, 22i, 22l, 22p, 23a, 23j, 23k, 23l, 23o, 23p, 23r, 24ba

```css
.seg { display: flex; background: var(--fill); border-radius: 10px; padding: 3px; gap: 2px; }
.seg b { flex: 1; height: 38px; display: grid; place-items: center; font-size: 15px; font-weight: 600; color: var(--ink-2); border-radius: 8px; }
.seg b.on { background: var(--card); color: var(--ink); font-weight: 700; box-shadow: 0 1px 2px rgba(15,30,44,.16); }
.seg-wrap { padding: 0 16px; flex: none; }
.seg.off b { color: var(--ink-3); }
```

## `MabarStepper`

Stepper − angka + dengan lebar angka tetap 60.

Kelas hi-fi: `.stepper`  
Dipakai di frame: 03d, 03e, 03f, 03g, 03i, 03j, 03k, 03m, 03n, 03p, 04h, 06w, 06x, 06y, 06z, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 14n, 15j, 15o, 19c, 19d, 19f, 19h, 23a, 23o, 23p, 23r

```css
.stepper { display: flex; align-items: center; gap: 4px; flex: none; }
.stepper i { font-style: normal; width: 36px; height: 36px; border-radius: 9px; background: var(--fill); display: grid; place-items: center; color: var(--ink-2); }
.stepper i.off { color: #C3CCD4; }
.stepper b { width: 60px; text-align: center; font-size: 22px; white-space: nowrap; }
.stepper b small { font-size: 12px; font-weight: 600; font-stretch: 100%; color: var(--ink-3); margin-left: 3px; }
```

## `MabarField`

Kotak isian.

Kelas hi-fi: `.field`, `.inline-field`, `.ph`, `.caret`  
Dipakai di frame: 02a, 02c, 02e, 03a, 03ats, 03b, 03c, 03d, 03e, 03f, 03g, 03h, 03i, 03j, 03k, 03l, 03m, 03n, 03o, 03p, 03q, 04f, 04g, 04j, 08a, 08b, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 13h, 13i, 13j, 14f, 14g, 14o, 15l, 15m, 15o, 15z1, 15z2, 15z3, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 23a, 24ba

```css
.field { background: var(--card); border-radius: 12px; box-shadow: inset 0 0 0 1.5px var(--edge); padding: 14px 16px; font-size: 16px; min-width: 0; }
.field.focus { box-shadow: inset 0 0 0 2px var(--court); }
.field.error { box-shadow: inset 0 0 0 2px var(--clay); }
.ph { color: var(--ink-3); }
.caret { display: inline-block; width: 2px; height: 1.1em; background: var(--court); vertical-align: -3px; margin-left: 1px; }
.inline-field { flex: 1; min-width: 0; height: 40px; border-radius: 9px; background: var(--paper); box-shadow: inset 0 0 0 1.5px var(--edge); display: flex; align-items: center; padding: 0 12px; font-size: 16px; }
.sheet .inline-field { background: var(--card); }
.body.ts13 .inline-field { font-size: 20.8px; }
```

## `NameListField`

Kotak teks nama + toolbar aksi (layar Pemain).

Kelas hi-fi: `.compose`  
Dipakai di frame: 02a, 02b, 02c, 02d, 02e, 13a, 13b, 13c, 13d, 13e, 13f, 13g, 24ba

```css
.compose { background: var(--card); border-radius: 12px; box-shadow: inset 0 0 0 1.5px var(--edge); flex: none; position: relative; }
.compose.focus { box-shadow: inset 0 0 0 2px var(--court); }
.compose .ta { padding: 14px 16px; font-size: 16px; line-height: 1.6; white-space: pre-line; min-height: calc(4 * 1.6em + 28px); max-height: calc(6 * 1.6em + 28px); overflow: hidden; }
.compose .thumb { position: absolute; right: 5px; top: 10px; width: 3px; height: 92px; border-radius: 2px; background: #C3CCD4; }
.compose .tools { display: flex; align-items: center; padding: 0 2px; border-top: 1px solid var(--line); }
.compose .tools .danger { margin-left: auto; }
```

## `RosterPreview`

Hasil parser: daftar bernomor dua kolom.

Kelas hi-fi: `.roster`  
Dipakai di frame: 02b, 02c, 02d, 13b, 13c, 13d, 13e, 13f, 13g

```css
.roster { background: var(--card); border-radius: 12px; padding: 0 16px; flex: none; }
.roster .rr { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; height: 40px; align-items: center; border-top: 1px solid var(--line); }
.roster .rr:first-child { border-top: 0; }
.roster span { display: flex; align-items: center; gap: 10px; min-width: 0; font-size: 16px; }
.roster b { width: 20px; text-align: right; font-size: 17px; color: var(--ink-3); flex: none; }
.roster i { font-style: normal; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; min-width: 0; }
```

## `PairList`

Daftar pasangan Fixed bernomor.

Kelas hi-fi: `.pairlist`  
Dipakai di frame: 04a, 04b, 04c, 04d, 04e, 04f, 04g, 04i, 04j, 14a, 14b, 14c, 14d, 14e, 14o, 19n, 19o, 19p, 19q, 19r, 19s, 19t, 19u, 19v, 19w, 19x, 19y

```css
.pairlist { background: var(--card); border-radius: 12px; padding: 0 16px; flex: none; }
.pairlist .pr { display: grid; grid-template-columns: 20px minmax(0, 1fr) minmax(0, 1fr); gap: 12px; height: 40px; align-items: center; border-top: 1px solid var(--line); font-size: 16px; }
.pairlist .pr:first-child { border-top: 0; }
.pairlist b { text-align: right; font-size: 17px; color: var(--ink-3); }
.pairlist i { font-style: normal; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.pairlist .none { color: var(--faint); }
.pairlist.edit .pr { height: 52px; grid-template-columns: 20px minmax(0, 1fr) minmax(0, 1fr) auto; }
.pairlist .pr.gg-pick { grid-template-columns: minmax(0, 1fr) auto; height: 52px; }
.pairlist .pr.gg-pick .chips { flex-wrap: nowrap; gap: 8px; }
.pairlist .pr.gg-pick .chip { width: 40px; height: 40px; padding: 0; justify-content: center; }
.pairlist .pr.gg-solo { grid-template-columns: minmax(0, 1fr); }
```

## `MabarChip`

Chip pilihan; .chips.cols = dua kolom rata 44 pt.

Kelas hi-fi: `.chips`, `.chip`  
Dipakai di frame: 04b, 04e, 04f, 04g, 04i, 04j, 07j, 07t, 07u, 07v, 07y, 14b, 14e, 14o, 14r, 15l, 15m, 15r, 15z1, 15z2, 15z3, 17b, 17c, 17d, 17g, 17j, 17l, 17p, 17s, 17t, 19m, 19n, 19r, 19s, 19t, 19v, 19w, 19x, 19y, 21n

```css
.chips { display: flex; flex-wrap: wrap; gap: 6px; }
.chip { height: 34px; padding: 0 12px; border-radius: 9px; background: var(--card); font-size: 15px; font-weight: 500; display: inline-flex; align-items: center; gap: 6px; box-shadow: inset 0 0 0 1px var(--line); white-space: nowrap; }
.chip.sel { background: var(--ink); color: #fff; box-shadow: none; }
.chip .x { color: var(--faint); }
.chips.cols { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
.chips.cols .chip { height: 44px; padding: 0 14px; font-size: 16px; min-width: 0; overflow: hidden; text-overflow: ellipsis; }
.pairlist .pr.gg-pick .chips { flex-wrap: nowrap; gap: 8px; }
.pairlist .pr.gg-pick .chip { width: 40px; height: 40px; padding: 0; justify-content: center; }
```

## `RoundTabs`

Tab round + label kanan; .strip bisa digeser dengan fade di tepi.

Kelas hi-fi: `.tabs`  
Dipakai di frame: 04h, 06a, 06b, 06c, 06d, 06e, 06v, 06w, 06x, 06y, 06z, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12l, 12m, 12q, 13k, 13l, 13m, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17r, 17s, 17t, 20a, 20b, 20c, 20e, 20g, 20i, 20j, 20k, 20l, 20m, 20o, 20p, 20q, 20r, 21a, 21b, 21c, 21d, 21e, 21f, 21i, 21j, 21o, 21p, 21q, 21r, 21s, 21t, 21u, 21v, 21w, 21x, 21y, 21z, 23b, 23c, 23d, 23e, 23f, 23g, 23h, 23i, 23m, 23n, 23o, 23p, 23q, 23r, 23s, 23t, 23u, 23v, 23w, 24a, 24b, 24c, 24d, 24e, 24f, 24g, 24h, 24i, 24j, 24k, 24l, 24m, 24n, 24p, 24q, 24r, 24t, 24u, 24v, 24w, 24x, 24z, 24aa, 24ac, 24ad, 24ae, 24af, 24ag, 24ah, 24ai, 24ao, 24ap, 24aq, 24ar, 24as, 24at, 24au, 24av, 24bb, 24bc, 24be

```css
.tabs { display: flex; align-items: flex-end; gap: 22px; padding: 0 16px; border-bottom: 1px solid var(--line); flex: none; }
.tabs b { padding: 6px 0 11px; font-size: 15px; font-weight: 700; color: var(--ink-3); display: flex; align-items: center; gap: 6px; }
.tabs b.on { color: var(--ink); box-shadow: inset 0 -2.5px 0 var(--ink); }
.tabs b.future { color: var(--ink-3); }
.tabs b.future .lk { width: 12px; height: 12px; fill: currentColor; }
.tabs .live { width: 7px; height: 7px; border-radius: 50%; background: var(--ball); box-shadow: 0 0 0 1px var(--ball-edge); }
.tabs .meta { margin-left: auto; font-size: 13px; color: var(--ink-3); padding-bottom: 12px; white-space: nowrap; }
.tabs .strip { flex: 1; min-width: 0; display: flex; align-items: flex-end; gap: 22px; overflow: hidden; }
.tabs .strip b { flex: none; }
.tabs .strip.end { justify-content: flex-end; }
.tabs .strip.fade-l { -webkit-mask-image: linear-gradient(90deg, transparent, #000 36px); mask-image: linear-gradient(90deg, transparent, #000 36px); }
.tabs .strip.fade-r { -webkit-mask-image: linear-gradient(270deg, transparent, #000 36px); mask-image: linear-gradient(270deg, transparent, #000 36px); }
.tabs .strip.gg-fade-lr { -webkit-mask-image: linear-gradient(90deg, transparent, #000 36px, #000 calc(100% - 36px), transparent); mask-image: linear-gradient(90deg, transparent, #000 36px, #000 calc(100% - 36px), transparent); }
.tabs.ts13 b { font-size: 19.5px; }
.tabs.ts13 .meta { font-size: 16.9px; }
```

## `MatchScoreRow`

Satu match gaya scorebug.

Kelas hi-fi: `.list`, `.bug`, `.team`  
Dipakai di frame: 04h, 06a, 06b, 06c, 06d, 06e, 06v, 06w, 06x, 06y, 06z, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 10a, 10b, 10d, 10e, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12k, 12l, 12m, 12q, 13k, 13l, 13m, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14v, 14w, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15u, 15v, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17r, 17s, 17t, 20a, 20b, 20c, 20e, 20g, 20i, 20j, 20k, 20l, 20m, 20o, 20p, 20q, 20r, 21b, 21c, 21e, 21f, 21i, 21o, 21q, 21s, 21v, 21z, 22j, 22k, 23b, 23c, 23d, 23e, 23f, 23g, 23m, 23n, 23q, 23r, 24a, 24b, 24c, 24d, 24e, 24f, 24g, 24h, 24i, 24j, 24k, 24l, 24m, 24n, 24p, 24q, 24r, 24t, 24u, 24v, 24w, 24x, 24z, 24aa, 24ac, 24ad, 24ae, 24af, 24ag, 24ah, 24ai, 24ao, 24ap, 24aq, 24ar, 24as, 24at, 24au, 24av, 24bb, 24bc, 24be

```css
.list { display: flex; flex-direction: column; gap: 8px; }
.bug { background: var(--card); border-radius: 12px; display: grid; grid-template-columns: 34px minmax(0, 1fr) auto; overflow: hidden; min-height: 84px; }
.bug .court { background: var(--c, #2F8F5B); color: #fff; display: grid; place-items: center; font-size: 19px; }
.bug .teams { padding: 12px 12px 12px 14px; display: flex; flex-direction: column; justify-content: center; gap: 8px; min-width: 0; }
.team { display: flex; align-items: center; gap: 8px; font-size: 16px; color: var(--ink-2); }
.team .nm { flex: 1; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.team .nm.split { display: flex; }
.team .nm.split > span { flex: 1 1 0; min-width: 0; overflow: hidden; text-overflow: ellipsis; }
.team .nm.split > .keep, .team .nm.split > .sep { flex: none; }
.team .nm.split > .sep { white-space: pre; }
.team .w { width: 7px; height: 7px; border-radius: 50%; flex: none; }
.team.win { color: var(--ink); font-weight: 700; }
.team.win .w { background: var(--ball); box-shadow: 0 0 0 1px rgba(15,30,44,.4); }
.team .w.swap { position: relative; color: var(--court); }
.team .w.swap .ic { position: absolute; left: 50%; top: 50%; width: 16px; height: 16px; transform: translate(-50%, -50%); }
.team .nm .swap-in { color: var(--ink); font-weight: 700; }
.team .sets { display: flex; gap: 12px; }
.team .s { width: 20px; text-align: right; font-size: 22px; line-height: 1; color: var(--ink); }
.team .s.l { color: var(--ink-3); }
.team .tag { font-size: 12px; font-weight: 800; letter-spacing: .02em; color: var(--clay); }
.bug .cta { align-self: center; margin-right: 12px; }
.bug.cancelled .team { color: var(--faint); text-decoration: line-through; }
.bug.cancelled .court { background: #C3CCD4; }
.bug .note-r { align-self: center; margin-right: 14px; font-size: 13px; color: var(--ink-3); }
.bug.wide { grid-template-columns: 42px minmax(0, 1fr) auto; }
.bug .court.timed { display: grid; grid-template-rows: minmax(0, 1fr) 26px; place-items: stretch; }
.bug .court.timed > span { display: grid; place-items: center; }
.bug .court.timed .cd { font-size: 13px; font-weight: 700; line-height: 1; background: rgba(15,30,44,.22); }
.bug .grp { font-size: 13px; font-weight: 700; line-height: 14px; color: var(--ink-3); margin-bottom: -4px; }
.bug .teams .gg-babak { font-size: 13px; font-weight: 700; line-height: 14px; color: var(--ink-3); margin-bottom: -2px; white-space: nowrap; }
.team .gg-seed { width: 22px; flex: none; font-size: 14px; color: var(--ink-3); }
.team.gg-tbd .nm { color: var(--ink-3); font-weight: 500; }
.body.ts13 .team { font-size: 20.8px; }
.body.ts13 .team .s { width: 26px; font-size: 28.6px; }
.body.ts13 .bug .court { font-size: 24.7px; }
.body.ts13 .bug .court.timed { grid-template-rows: minmax(0, 1fr) auto; }
.body.ts13 .bug .court.timed .cd { font-size: 16.9px; min-height: 26px; }
```

## `RestingList`

Yang istirahat di round ini (+ prioritas round berikutnya).

Kelas hi-fi: `.rest`  
Dipakai di frame: 06a, 06b, 06c, 06d, 06e, 06y, 06aa, 06ab, 06ac, 06f, 06fts, 06g, 06h, 06i, 06j, 06k, 06l, 06m, 06n, 06o, 06p, 06q, 06r, 06s, 06t, 06u, 08a, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 12a, 12b, 12c, 12d, 12e, 12f, 12g, 12s, 12h, 12i, 12l, 12m, 12q, 13k, 13l, 13m, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15z1, 15z2, 15z3, 15z4, 16a, 16b, 16c, 16d, 16e, 16f, 16g, 17a, 17b, 17c, 17d, 17e, 17f, 17g, 17h, 17i, 17j, 17k, 17l, 17m, 17n, 17o, 17p, 17q, 17s, 17t

```css
.rest { display: flex; flex-direction: column; gap: 6px; flex: none; }
.rest .ghead { margin: 0; }
.rest .names { display: grid; grid-template-columns: 1fr 1fr; gap: 0 12px; padding: 0 4px; }
.rest .names span { font-size: 13px; font-weight: 600; line-height: 22px; color: var(--ink-2); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.rest .prio { color: var(--ink); }
.rest.later .names span { color: var(--ink-3); font-weight: 500; }
.rest .names.clubs > div { display: flex; flex-direction: column; min-width: 0; }
.rest .names.clubs .club { font-size: 13px; font-weight: 500; line-height: 22px; color: var(--ink-3); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.body.ts13 .rest .names span { font-size: 16.9px; line-height: 28.6px; }
```

## `ScoreBoard / ScoreKeypad`

Papan skor + keypad sendiri.

Kelas hi-fi: `.board`, `.bhead`, `.brow`, `.cell`, `.feedback`, `.keypad`, `.key`, `.setctl`  
Dipakai di frame: 07a, 07b, 07c, 07d, 07e, 07f, 07g, 07h, 07i, 07j, 07k, 07l, 07m, 07n, 07o, 07p, 07q, 07r, 07s, 07t, 07u, 07v, 07w, 07x, 07y, 14q, 14r, 15q, 15r, 21g, 21h, 21k, 21l, 21m, 21n, 24s, 24y, 24ab, 24aj, 24ak, 24al, 24am, 24an

```css
.board { margin: 4px 16px 0; background: var(--ink); color: #fff; border-radius: 16px; overflow: hidden; flex: none; }
.bhead { display: grid; grid-template-columns: minmax(0, 1fr) repeat(3, 58px); gap: 6px; padding: 12px 16px 0; font-size: 12px; font-weight: 700; color: rgba(255,255,255,.5); }
.bhead span { text-align: center; }
.brow { display: grid; grid-template-columns: minmax(0, 1fr) repeat(3, 58px); gap: 6px; align-items: center; padding: 10px 16px; }
.brow + .brow { border-top: 1px solid rgba(255,255,255,.08); }
.brow .nm { display: grid; grid-template-columns: 10px minmax(0, 1fr); column-gap: 10px; align-items: center; font-size: 20px; font-weight: 700; line-height: 1.25; min-width: 0; }
.brow .nm > span { min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.brow .nm .w { width: 10px; height: 10px; border-radius: 50%; }
.brow.win .nm .w { background: var(--ball); }
.brow.lose .nm { color: rgba(255,255,255,.5); }
.cell { height: 64px; border-radius: 10px; display: grid; place-items: center; font-size: 44px; line-height: 1; color: rgba(255,255,255,.95); }
.cell.empty { color: rgba(255,255,255,.22); }
.cell.lost { color: rgba(255,255,255,.5); }
.cell.active { background: rgba(255,255,255,.09); color: var(--ball); box-shadow: inset 0 -3px 0 var(--ball); }
.cell.auto { color: rgba(255,255,255,.4); }
.cell.na { color: transparent; }
.brow.xl { grid-template-columns: minmax(0, 1fr) 128px; padding-block: 14px; }
.brow.xl .cell { height: 92px; font-size: 76px; }
.feedback { padding: 12px 20px 0; font-size: 15px; color: var(--ink-2); }
.feedback.err { color: var(--clay); font-weight: 600; }
.setctl { display: flex; gap: 8px; padding: 12px 16px 0; }
.keypad { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; padding: 24px 16px 34px; flex: none; }
.key { height: 54px; border-radius: 12px; background: var(--card); display: grid; place-items: center; font-size: 26px; font-weight: 700; font-stretch: 85%; color: var(--ink); }
.key.fn { font-size: 15px; font-weight: 600; font-stretch: 100%; color: var(--ink-2); }
.key.ok { background: var(--ink); color: #fff; font-size: 16px; font-stretch: 100%; }
.key.ok.off { background: var(--fill); color: var(--faint); }
.key.off { background: transparent; color: #C3CCD4; box-shadow: inset 0 0 0 1px var(--line); }
.pinpad .feedback { padding: 0; min-height: 21px; display: flex; align-items: center; gap: 8px; }
.key.blank { visibility: hidden; }
```

## `StandingTable`

Tabel klasemen.

Kelas hi-fi: `.rank`, `.rrow`  
Dipakai di frame: 09a, 09b, 09c, 09d, 09e, 09f, 09g, 09h, 09i, 09j, 09k, 09l, 09m, 12j, 13n, 13o, 13p, 14p, 14s, 14t, 14u, 15s, 15t, 20d, 20f, 20h, 20n, 20s, 22a, 22b, 22c, 22d, 22e, 22f, 22g, 22h, 22i, 23c, 23e, 23f, 23j, 23k, 23l

```css
.rank { margin: 0 16px; background: var(--card); border-radius: 12px; overflow: hidden; flex: none; }
.rrow { display: grid; grid-template-columns: 30px minmax(0, 1fr) 30px 52px 36px 44px; gap: 6px; align-items: center; min-height: 44px; padding: 0 14px; border-top: 1px solid var(--line); font-size: 16px; }
.rrow:first-child { border-top: 0; }
.rrow.head { min-height: 34px; font-size: 12px; font-weight: 700; color: var(--ink-3); }
.rrow.head span:nth-child(n+3) { text-align: right; }
.rrow .r { font-size: 20px; text-align: center; color: var(--ink-2); }
.rrow .r.lead { width: 28px; height: 28px; border-radius: 50%; background: var(--ball); color: var(--ink); display: grid; place-items: center; font-size: 17px; box-shadow: inset 0 0 0 1px var(--ball-edge); }
.rrow .nm { font-weight: 600; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.rrow .nm small { display: block; font-size: 12.5px; font-weight: 500; color: var(--ink-3); }
.rrow .pname { font-size: var(--pn, 16px); }
.rrow.two { min-height: 62px; }
.rrow.two .nm { white-space: normal; overflow-wrap: anywhere; display: -webkit-box; -webkit-box-orient: vertical; -webkit-line-clamp: 2; }
.rrow .mp, .rrow .c3, .rrow .df { text-align: right; font-size: 18px; color: var(--ink-2); }
.rrow .c4 { text-align: right; font-size: 22px; }
.rrow.sub { min-height: 32px; background: #F5F7F9; font-size: 12px; font-weight: 700; color: var(--ink-3); }
.rrow.idle { color: var(--ink-3); }
.rrow.idle .nm { font-weight: 500; }
.rrow.idle .mp, .rrow.idle .c3, .rrow.idle .df, .rrow.idle .c4, .rrow.idle .r { color: #A3AEB8; }
.rank.gg-akhir .rrow { grid-template-columns: 30px minmax(0, 1fr) auto; }
.rrow .gg-bk { text-align: right; font-size: 16px; font-weight: 600; color: var(--ink-2); white-space: nowrap; }
.rrow .gg-bk.top { font-weight: 800; color: var(--ink); }
.rrow .gg-bk.g { font-weight: 500; color: var(--ink-3); }
.rrow .nm.gg-q { display: grid; grid-template-columns: minmax(0, 1fr) auto; align-items: center; column-gap: 8px; }
.rrow .nm.gg-q > span { min-width: 0; overflow: hidden; text-overflow: ellipsis; }
.rrow .gg-slot { font-size: 13px; font-weight: 800; font-stretch: 80%; color: var(--ink-3); }
.rank.gg-wc { margin: 0; background: var(--paper); }
.rank.gg-wc .rrow { grid-template-columns: 36px minmax(0, 1fr) 44px 84px; min-height: 52px; padding: 0 12px; }
.rank.gg-wc .rrow.head { min-height: 32px; }
.rank.gg-wc .rrow .nm { display: flex; align-items: baseline; gap: 8px; }
.rank.gg-wc .rrow .nm small { display: inline; font-size: 13px; font-weight: 700; font-stretch: 80%; color: var(--ink-3); }
.rank.gg-wc .rrow .r { font-size: 18px; }
.rank.gg-wc .rrow .gg-slot { font-size: 15px; color: var(--ink); }
.rank.gg-wc .rrow.out .nm, .rank.gg-wc .rrow.out .c4, .rank.gg-wc .rrow.out .df { color: var(--ink-3); font-weight: 500; }
.rank.gg-wc .radio { width: 22px; height: 22px; border-radius: 50%; box-shadow: inset 0 0 0 2px #B9C4CE; }
.rank.gg-wc .rrow.on { background: var(--card); }
.rank.gg-wc .rrow.on .radio { box-shadow: inset 0 0 0 7px var(--ink); }
```

## `StatLine`

Empat angka di Detail.

Kelas hi-fi: `.statline`  
Dipakai di frame: 10a, 10b, 10c, 10d, 10e, 12k, 14v, 14w, 15u, 15v, 22j, 22k

```css
.statline { display: grid; grid-template-columns: repeat(4, 1fr); background: var(--card); border-radius: 12px; overflow: hidden; flex: none; }
.statline div { padding: 14px 6px 12px; text-align: center; border-left: 1px solid var(--line); }
.statline div:first-child { border-left: 0; }
.statline b { display: block; font-size: 28px; line-height: 1; }
.statline span { display: block; font-size: 12px; color: var(--ink-3); margin-top: 6px; }
.statline.s5 { grid-template-columns: minmax(0, 4fr) minmax(0, 4fr) minmax(0, 4fr) minmax(0, 5fr) minmax(0, 5fr); }
.statline.s5 div { padding: 14px 4px 12px; }
.statline.s5 span { white-space: nowrap; }
```

## `showMabarSheet`

Bottom sheet (lima jenis footer).

Kelas hi-fi: `.sheet`, `.grab`, `.scrim`, `.opt`  
Dipakai di frame: 01h, 01i, 03d, 03e, 03f, 03g, 03i, 03j, 03k, 03m, 03n, 03p, 04d, 04h, 04i, 04j, 06e, 06w, 06x, 06y, 06z, 06j, 06k, 08a, 08b, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 07j, 07q, 07r, 07t, 07u, 07v, 07w, 07y, 12b, 12c, 12d, 12e, 12q, 14d, 14k, 14n, 14r, 14y, 15c, 15h, 15j, 15k, 15l, 15m, 15o, 15r, 15y, 15z1, 15z2, 15z3, 16c, 16e, 16f, 16g, 17b, 17c, 17d, 17g, 17i, 17j, 17l, 17p, 17s, 17t, 19c, 19d, 19e, 19f, 19g, 19h, 19j, 19y, 20g, 20i, 20j, 20k, 20l, 20o, 20r, 21k, 21n, 21z, 22u, 23a, 23c, 23d, 23e, 23f, 23g, 23n, 23o, 23p, 23q, 23r, 24b, 24c, 24f, 24i, 24j, 24k, 24l, 24n, 24o, 24r, 24ae, 24ap, 24ar, 24at, 24aw, 24ax, 24ay, 24az

```css
.sheet .inline-field { background: var(--card); }
.scrim { position: absolute; inset: 0; background: rgba(15,30,44,.46); }
.sheet { position: absolute; left: 0; right: 0; bottom: 0; background: var(--card); border-radius: 22px 22px 0 0; padding: 8px 16px 34px; display: flex; flex-direction: column; gap: 16px; max-height: 92%; }
.grab { width: 38px; height: 5px; border-radius: 3px; background: var(--line); margin: 0 auto; flex: none; }
.sheet h2 { margin: 0; font-size: 21px; font-weight: 800; font-stretch: 95%; }
.sheet .shead { display: flex; align-items: flex-start; gap: 12px; }
.sheet .shead > div { flex: 1; }
.sheet .shead p { font-size: 14px; color: var(--ink-3); margin-top: 2px; }
.sheet .group { background: var(--paper); }
.sheet .sfix { display: flex; flex-direction: column; gap: 16px; flex: none; margin: 0 -16px -16px; padding: 0 16px 16px; position: relative; z-index: 1; background: var(--card); }
.sheet .sfix.under { box-shadow: 0 1px 0 var(--line); }
.sheet .sscroll { flex: 1; min-height: 0; overflow: hidden; display: flex; flex-direction: column; gap: 16px; padding-bottom: 16px; }
.sheet .sfoot { display: flex; gap: 10px; flex: none; margin: -16px -16px 0; padding: 12px 16px 0; position: relative; z-index: 1; background: var(--card); }
.sheet .sfoot.over { box-shadow: 0 -1px 0 var(--line); }
.opt { display: flex; align-items: center; gap: 14px; min-height: 60px; padding: 0 16px; border-radius: 12px; background: var(--paper); font-size: 17px; font-weight: 600; }
.opt .radio { width: 22px; height: 22px; border-radius: 50%; box-shadow: inset 0 0 0 2px #B9C4CE; flex: none; }
.opt.on { background: var(--ink); color: #fff; }
.opt.on .radio { box-shadow: inset 0 0 0 7px var(--ball); }
.opt small { display: block; font-size: 13px; font-weight: 500; opacity: .7; }
.dialog .opt { min-height: 52px; }
.opt .slot { margin-left: auto; font-size: 20px; color: var(--ball); }
.opt.off { color: var(--ink-3); }
.opt.off .radio { box-shadow: inset 0 0 0 2px var(--line); }
.opt.off small { opacity: 1; }
```

## `showMabarConfirm`

Dialog konfirmasi (varian bahaya / lanjut).

Kelas hi-fi: `.dialog`, `.dactions`  
Dipakai di frame: 01h, 04d, 04i, 04j, 06e, 06j, 07q, 07r, 07u, 07v, 07w, 12b, 12e, 14d, 14k, 14y, 15c, 15h, 15y, 16e, 17i, 19y, 20g, 20k, 20o, 20r, 21k, 21z, 22u, 23d, 23g, 24b, 24c, 24k, 24l, 24n, 24o, 24ae, 24at, 24aw, 24ax, 24ay, 24az

```css
.dialog { position: absolute; left: 24px; right: 24px; top: 50%; transform: translateY(-50%); background: var(--card); border-radius: 18px; padding: 22px 20px 12px; display: flex; flex-direction: column; gap: 8px; }
.dialog h2 { margin: 0; font-size: 19px; font-weight: 800; }
.dialog p { font-size: 15px; color: var(--ink-2); line-height: 1.5; }
.dactions { display: flex; justify-content: flex-end; gap: 4px; margin-top: 10px; }
.dactions .txtbtn { color: var(--ink-2); }
.dactions .txtbtn.go { color: var(--court); }
.dactions .txtbtn.danger { color: var(--clay); }
.dialog .glabel { margin: 6px 0 -2px; padding: 0; }
.dialog .optlist { margin: 2px 0; }
.dialog .opt { min-height: 52px; }
.dialog .bracket { display: flex; flex-direction: column; margin: 2px 0 4px; }
.dialog .bracket .bm { display: grid; grid-template-columns: 36px 24px minmax(0, 1fr); column-gap: 8px; row-gap: 2px; align-items: baseline; padding: 8px 0; }
.dialog .bracket .bm + .bm { border-top: 1px solid var(--line); }
.dialog .bracket .bm b { font-size: 15px; grid-row: span 2; }
.dialog .bracket .bm .sl { font-size: 13px; font-weight: 800; font-stretch: 80%; color: var(--ink-3); }
.dialog .bracket .bm .pn { font-size: 15px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.dialog .bracket.wc .bm { grid-template-columns: 36px 58px minmax(0, 1fr); }
```

## `MabarMenu`

Menu ⋯.

Kelas hi-fi: `.menu`  
Dipakai di frame: 06d, 06i, 12a, 12f, 14j, 15g, 16d, 23m, 24a, 24h, 24q, 24w, 24aq, 24av, 24bc

```css
.menu { position: absolute; right: 12px; top: 100px; width: 250px; background: var(--card); border-radius: 14px; padding: 6px 0; box-shadow: 0 16px 40px rgba(15,30,44,.2), 0 0 0 1px var(--line); }
.menu .mi { display: flex; align-items: center; gap: 12px; height: 48px; padding: 0 16px; font-size: 16px; color: var(--ink); }
.menu .mi svg { color: var(--ink-3); }
.menu .mi.danger, .menu .mi.danger svg { color: var(--clay); }
.menu .mi.off { color: var(--faint); }
.menu .mi.off svg { color: #C3CCD4; }
.menu hr { border: 0; border-top: 1px solid var(--line); margin: 6px 0; }
.menu .mi .on-dot { margin-left: auto; width: 7px; height: 7px; border-radius: 50%; background: var(--ball); box-shadow: 0 0 0 1px var(--ball-edge); }
.menu .mi .mmeta { margin-left: auto; font-size: 14px; font-weight: 600; color: var(--ink-3); font-variant-numeric: tabular-nums; }
```

## `MabarToast`

Toast.

Kelas hi-fi: `.toast`  
Dipakai di frame: 11c, 11n, 11r, 12g, 12s, 12q, 24d, 24e, 24m, 24x, 24y, 24z, 24aa, 24ab, 24ag, 24aj, 24an, 24ao, 24as, 24au, 24az, 24ba, 24bb, 24be, 24bf

```css
.toast { position: absolute; left: 16px; right: 16px; bottom: 118px; background: var(--ink); color: #fff; border-radius: 12px; padding: 14px 16px; font-size: 15px; display: flex; align-items: center; gap: 10px; }
.toast svg { color: var(--ball); }
.toast.act { flex-wrap: wrap; row-gap: 2px; padding-bottom: 4px; }
.toast.act .tx { flex: 1 1 calc(100% - 30px); }
.toast .tact { margin: 0 -10px 0 auto; height: 44px; padding: 0 12px; border-radius: 10px; display: flex; align-items: center; justify-content: center; font-weight: 700; font-size: 15px; color: var(--ball); white-space: nowrap; }
```

## `CourtBanner (CourtPainter)`

Banner lapangan Beranda; painter yang sama dipakai generator ikon app.

Kelas hi-fi: `.court-band`, `.marks`, `.wordmark`, `.liveblock`, `.sportname`, `.prog`  
Dipakai di frame: 01a, 01b, 01c, 01d, 01e, 01f, 01g, 01h, 01i, 14x, 14y, 15w, 15x, 15y, 22s, 22t, 22u, 24o, 24aw, 24ax, 24ay, 24az, 24bd, 24bf

```css
.court-band { position: relative; flex: none; color: #fff; overflow: hidden; }
.court-band > svg.lines { position: absolute; inset: 0; }
.marks { opacity: .35; }
.wordmark { position: absolute; left: 16px; top: 58px; display: flex; align-items: center; gap: 9px; font-size: 28px; font-weight: 800; font-stretch: 125%; letter-spacing: -0.01em; line-height: 1; }
.liveblock { position: absolute; left: 16px; top: 124px; width: 266px; display: flex; flex-direction: column; gap: 12px; }
.liveblock .sub { font-size: 14px; }
.liveblock .big { font-size: 54px; line-height: .88; }
.prog { height: 5px; border-radius: 3px; background: rgba(255,255,255,.2); overflow: hidden; }
.prog i { display: block; height: 100%; background: var(--ball); }
.liveblock .foot { display: flex; align-items: center; justify-content: space-between; gap: 12px; font-size: 14px; }
.liveblock .btn { flex: none; height: 46px; min-height: 46px; }
.court-band.fill { flex: 1; min-height: 0; }
.sportname { position: absolute; left: 16px; top: 140px; font-size: 76px; line-height: .9; color: #fff; }
```

## `HomePanel / SportPicker`

Panel bawah Beranda.

Kelas hi-fi: `.homepanel`, `.pick`, `.pickt`, `.rowic`  
Dipakai di frame: 01a, 01b, 01c, 01d, 01e, 01f, 01h, 01i, 12c, 12d, 12e, 12q, 14x, 14y, 15w, 15x, 15y, 22s, 22t, 22u, 24f, 24i, 24j, 24k, 24l, 24n, 24o, 24r, 24ae, 24ap, 24ar, 24aw, 24ax, 24ay, 24az, 24bd, 24bf

```css
.homepanel { position: relative; margin-top: -24px; background: var(--card); border-radius: 24px 24px 0 0; padding: 20px 16px 34px; display: flex; flex-direction: column; gap: 12px; box-shadow: 0 -12px 32px rgba(15,30,44,.2); flex: none; }
.homepanel h2 { margin: 0; font-size: 18px; font-weight: 800; font-stretch: 95%; }
.homepanel .group { background: var(--paper); }
.pick { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.pickt { height: 76px; border-radius: 14px; background: var(--paper); display: flex; align-items: center; gap: 10px; padding: 0 14px; color: var(--ink-2); }
.pickt img { height: 50px; width: auto; }
.pickt b { font-size: 18px; }
.pickt.on { background: var(--card); color: var(--ink); box-shadow: inset 0 0 0 2px var(--ink); }
.pickt.on img { filter: brightness(.35); }
.rowic { width: 38px; height: 38px; border-radius: 10px; background: var(--card); display: grid; place-items: center; color: var(--court); flex: none; }
```

## `ModePicker`

Kartu Fixed / Mixed.

Kelas hi-fi: `.modes`, `.mode`, `.modeart`  
Dipakai di frame: 03a, 03ats, 03b, 03c, 03d, 03e, 03f, 03g, 03h, 03i, 03j, 03k, 03l, 03m, 03n, 03o, 03p, 03q, 13h, 13i, 13j, 14f, 14g, 19a, 19b, 19c, 19d, 19e, 19f, 19g, 19h, 19i, 19j, 19k, 19l, 23a

```css
.modes { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; }
.modes.m3 { grid-template-columns: repeat(3, 1fr); gap: 8px; }
.mode { background: var(--card); border-radius: 14px; padding: 12px 8px; display: flex; flex-direction: column; align-items: center; gap: 6px; text-align: center; box-shadow: inset 0 0 0 1.5px var(--line); }
.modeart { display: flex; align-items: center; justify-content: center; gap: 2px; height: 32px; color: var(--ink-3); }
.modeart .p { width: 30px; height: 30px; fill: currentColor; }
.modeart .c { width: 16px; height: 16px; fill: currentColor; }
.mode.on .modeart { color: var(--ink); }
.mode b { font-size: 17px; }
.mode.on { box-shadow: inset 0 0 0 2px var(--ink); }
.body.ts13 .mode b { font-size: 22.1px; white-space: nowrap; }
.body.ts13 .mode b.fit { font-size: 21px; }
```

## `CourtColorPicker`

Lingkaran warna court.

Kelas hi-fi: `.swatches`, `.swatch`, `.dot`  
Dipakai di frame: 03g, 03i, 03j, 03k, 03n, 04h, 06w, 06x, 06y, 06z, 08c, 08d, 08e, 08f, 08g, 08h, 08i, 08j, 08k, 14n, 15j, 15o

```css
.dot { width: 14px; height: 14px; border-radius: 50%; flex: none; }
.swatches { display: grid; grid-template-columns: repeat(5, 1fr); gap: 12px; }
.swatch { aspect-ratio: 1; border-radius: 50%; display: grid; place-items: center; color: #fff; }
.swatch.on { box-shadow: 0 0 0 3px var(--card), 0 0 0 5px var(--ink); }
.swatch.n { font-size: 19px; }
```

## `SharePoster`

Kartu/gambar Bagikan dan pemilih tema.

Kelas hi-fi: `.poster`, `.themes`, `.theme`, `.poster-pair`  
Dipakai di frame: 11a, 11b, 11c, 11d, 11e, 11f, 11g, 11h, 11i, 11j, 11k, 11s, 11l, 11m, 11n, 11r, 11o, 11p, 11q, 13q, 13r, 13s, 13t, 13u, 13v, 13w, 13x, 18a, 18b, 18c, 18d, 18e, 18f, 18g, 18h, 18i, 18j, 18k, 18l, 18m, 18n, 18o, 18p, 18q, 18r, 18s, 18t, 22l, 22m, 22n, 22o, 22p, 22q, 22r

```css
.poster { position: relative; overflow: hidden; color: var(--pink, #fff); font-family: var(--f); border-radius: 14px; flex: none; }
.poster .pin { position: absolute; inset: 0; padding: 22px; display: flex; flex-direction: column; }
.poster .eyebrow { font-size: 11px; font-weight: 700; letter-spacing: .08em; text-transform: uppercase; opacity: .75; }
.poster h3 { margin: 6px 0 0; font-size: 26px; font-weight: 800; font-stretch: 95%; line-height: 1.05; display: flex; align-items: center; gap: 8px; }
.poster .prow { display: grid; grid-template-columns: 32px minmax(0, 1fr) auto; gap: 8px; align-items: baseline; padding: 6px 0; border-top: 1px solid color-mix(in srgb, currentColor 18%, transparent); font-size: 14px; }
.poster .prow:first-child { border-top: 0; }
.poster .prow .r { font-size: 18px; }
.poster .prow .nm { font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.poster .prow .pt { font-size: 18px; }
.poster .prow .pt small { font-size: 11px; font-weight: 600; font-stretch: 100%; opacity: .7; margin-left: 3px; }
.poster .foot { margin-top: auto; display: flex; justify-content: space-between; align-items: flex-end; font-size: 11.5px; opacity: .8; }
.poster .wm { position: absolute; right: -18px; bottom: -14px; width: 150px; opacity: .12; }
.poster .more { font-size: 12.5px; opacity: .75; padding-top: 6px; }
.poster .rows { margin-top: 12px; flex: 1; min-height: 0; display: flex; flex-direction: column; }
.poster .cols { margin-top: 12px; flex: 1; min-height: 0; display: grid; grid-auto-flow: column; grid-template-columns: 1fr 1fr; grid-template-rows: repeat(var(--k), minmax(0, 1fr)); column-gap: 14px; }
.poster .cols .prow.top { border-top: 0; }
.poster .rows .prow, .poster .cols .prow { flex: 1; min-height: 0; align-items: center; padding: 0; line-height: 1.1; }
.poster .cols .prow { grid-template-columns: 24px minmax(0, 1fr) auto; gap: 6px; }
.poster .prow .r::before { content: "#"; opacity: .55; }
.poster .prow.gold .r { justify-self: start; background: #E3B341; color: #0F1E2C; padding: 0 .3em; margin-left: -.3em; border-radius: .35em; line-height: 1; }
.poster .prow.gold .r::before { opacity: .6; }
.poster .prow.gold .nm, .poster .prow.gold .nm2 { font-weight: 800; }
.themes { display: flex; flex-wrap: wrap; gap: 6px; }
.theme { width: 30px; height: 30px; border-radius: 50%; box-shadow: inset 0 0 0 1px rgba(0,0,0,.08); display: grid; place-items: center; }
.theme.on { box-shadow: 0 0 0 3px var(--paper), 0 0 0 5px var(--ink); }
.theme.soft { box-shadow: inset 0 0 0 1px rgba(15,30,44,.2); }
.theme.soft.on { box-shadow: inset 0 0 0 1px rgba(15,30,44,.2), 0 0 0 3px var(--paper), 0 0 0 5px var(--ink); }
.poster-pair { display: flex; gap: 14px; align-items: flex-start; line-height: 1.4; }
.podium .psig, .poster .lk .psig { height: 26px; display: flex; align-items: center; justify-content: space-between; gap: 10px; }
.podium .wmk, .poster .lk .wmk { display: flex; align-items: center; gap: 5px; font-size: 10.5px; font-weight: 800; font-stretch: 125%; line-height: 1; white-space: nowrap; }
.podium .wmk svg, .poster .lk .wmk svg { width: 12px; height: 12px; display: block; flex: none; }
.podium .facts, .poster .lk .facts { min-width: 0; font-size: 9.5px; font-weight: 500; color: var(--psub); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.podium.story .psig, .poster .lk.story .psig { height: 34px; }
.podium .safe, .poster .lk .safe { display: none; }
.doc .podium .safe, .doc .poster .lk .safe { display: block; position: absolute; left: 0; right: 0; height: 84px; pointer-events: none; background: repeating-linear-gradient(135deg, transparent 0 7px, rgba(127,127,127,.32) 7px 8px); }
.doc .podium .safe.t, .doc .poster .lk .safe.t { top: 0; border-bottom: 1px dashed var(--hfg, #fff); }
.doc .podium .safe.b, .doc .poster .lk .safe.b { bottom: 0; border-top: 1px dashed var(--hfg, #fff); }
.poster-pair.wrap { flex-wrap: wrap; max-width: 1108px; }
.themes.fit { flex-wrap: nowrap; align-items: center; min-height: 30px; }
.themes.fit .theme { width: 27px; height: 27px; flex: none; }
.poster .lk { position: absolute; inset: 0; color: var(--hfg, #fff); line-height: 1.2; font-variant-numeric: tabular-nums; text-align: left; }
.poster .lk .scene { position: absolute; inset: 0; display: block; }
.poster .lk .lhead { position: absolute; left: 22px; right: 22px; top: 22px; }
.poster .lk .ltitle { font-size: 22px; font-weight: 800; font-stretch: 95%; line-height: 1.1; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
.poster .lk .ltitle.two { font-size: 18.5px; }
.poster .lk .lsub { margin-top: 4px; font-size: 12.5px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.poster .lk.story .lhead { top: 98px; }
.poster .lk.story .ltitle { font-size: 27px; }
.poster .lk.story .ltitle.two { font-size: 23px; }
.poster .lk.story .lsub { margin-top: 6px; font-size: 15px; }
.poster .lk .lpanel { position: absolute; left: 14px; right: 14px; bottom: 14px; background: rgba(var(--panel, 15,30,44), .86); color: var(--pfg, #fff); border-radius: 14px; padding: 6px 12px 0; display: flex; flex-direction: column; --rc: 30px; --cg: 8px; --fr: 15px; --fn: 13.5px; --fv: 16px; --fs: 10.5px; --nmax: 12.5px; }
.poster .lk.card .lpanel { left: 13px; right: 13px; }
.poster .lk.story .lpanel { bottom: 84px; --fr: 14px; --fv: 15px; --nmax: 15px; }
.poster .lk .lpanel.two { padding: 6px 10px 0; --rc: 22px; --cg: 5px; --fr: 13px; --fn: 12px; --fv: 13.5px; --fs: 10px; }
.poster .lk .lcols { display: grid; grid-auto-flow: column; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); grid-template-rows: repeat(var(--k), auto); column-gap: 14px; position: relative; }
.poster .lk .lclub { height: calc(var(--row) * 2); grid-row: span 2; display: flex; flex-direction: column; justify-content: center; gap: calc(2px * var(--s)); min-width: 0; border-bottom: 1px solid var(--pline); line-height: 1.1; }
.poster .lk .lclub .cn { font-size: calc(var(--fn) * 1.06 * var(--s)); font-weight: 800; font-stretch: 95%; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.poster .lk .lclub small { font-size: calc(var(--fs) * var(--s)); font-weight: 600; color: var(--psub); white-space: nowrap; }
.poster .lk .lcols::after { content: ""; position: absolute; left: 50%; top: 3px; bottom: 3px; width: 1px; background: var(--pline); }
.poster .lk .prow { height: var(--row); display: grid; grid-template-columns: calc(var(--rc) * var(--s, 1)) minmax(0, 1fr) auto; gap: 0 calc(var(--cg) * var(--s, 1)); align-items: center; padding: 0; border-top: 0; border-bottom: 1px solid var(--pline); line-height: 1; }
.poster .lk .prow .r { font-size: calc(var(--fr) * var(--s, 1)); justify-self: start; white-space: nowrap; }
.poster .lk .prow .r::before { content: "#"; color: var(--psub); opacity: 1; }
.poster .lk .prow.gold .r { background: #E3B341; color: #0F1E2C; padding: .08em .3em; margin-left: -.3em; border-radius: .35em; }
.poster .lk .prow.gold .r::before { color: inherit; opacity: .75; }
.poster .lk .prow .nm, .poster .lk .prow .nm2 { font-size: calc(min(var(--fn) * var(--s, 1), var(--nmax)) * var(--kn, 1)); font-weight: 600; font-stretch: 88%; min-width: 0; }
.poster .lk .prow .nm { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; line-height: 1.2; }
.poster .lk .prow.gold .nm, .poster .lk .prow.gold .nm2 { font-weight: 800; }
.poster .lk .prow .pt { font-size: calc(var(--fv) * var(--s, 1)); white-space: nowrap; display: grid; grid-template-columns: var(--vw, auto) var(--rw, auto); column-gap: calc(3px * var(--s, 1)); align-items: baseline; text-align: right; }
.poster .lk .prow .pt small { font-size: calc(var(--fs) * var(--s, 1)); font-weight: 600; font-stretch: 100%; color: var(--psub); opacity: 1; margin-left: 0; text-align: left; }
.poster .pscore { margin-top: 8px; border-bottom: 1px solid color-mix(in srgb, currentColor 18%, transparent); }
.poster .pscore .ps { display: grid; grid-template-columns: minmax(0, 1fr) auto 30px; gap: 8px; align-items: center; height: 26px; border-top: 1px solid color-mix(in srgb, currentColor 18%, transparent); }
.poster .pscore .ps .nm { font-size: 16px; font-weight: 800; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.poster .pscore .ps small { font-size: 11px; font-weight: 600; opacity: .75; font-variant-numeric: tabular-nums; }
.poster .pscore .ps b { font-size: 24px; line-height: 1; text-align: right; }
.poster .pclub { display: flex; justify-content: space-between; align-items: flex-end; gap: 8px; height: 18px; padding-bottom: 2px; font-size: 10.5px; font-weight: 700; letter-spacing: .08em; text-transform: uppercase; opacity: .75; flex: none; }
.poster .pclub span:first-child { min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.poster .pclub span:last-child { flex: none; white-space: nowrap; letter-spacing: 0; text-transform: none; font-weight: 500; font-size: 11.5px; }
.poster .pclub + .prow { border-top: 0; }
.poster .cols.clubs { grid-auto-flow: row; grid-template-rows: minmax(0, 1fr); }
.poster .cols.clubs > div { display: grid; grid-template-rows: auto repeat(var(--k), minmax(0, 1fr)); min-width: 0; min-height: 0; }
.podium .val.gg-bk.g, .poster .lk .prow .pt.gg-bk.g { font-weight: 600; color: var(--psub); }
.poster .lk .prow .pt.gg-bk { display: block; font-size: calc(min(var(--fn) * var(--s, 1), var(--nmax))); font-weight: 800; font-stretch: 88%; line-height: 1.2; }
```

## `PodiumPoster (PodiumScenePainter)`

Poster Ringkas: ilustrasi podium sudut lapangan (Feed · Story · kartu) + panel nama.

Kelas hi-fi: `.podium`  
Dipakai di frame: 11a, 11c, 11d, 11n, 11o, 13q, 13r, 18a, 18b, 18c, 18d, 18e, 18f, 18g, 18h, 18i, 18j, 18k, 18l, 18m, 18n, 18o, 18p, 18q, 18r, 18s, 18t, 22l, 22m, 22n, 22o

```css
.podium { position: relative; overflow: hidden; width: 360px; flex: none; border-radius: 4px; font-family: var(--f); color: var(--hfg, #fff); line-height: 1.2; font-variant-numeric: tabular-nums; text-align: left; }
.podium.feed { height: 360px; }
.podium.story { height: 640px; }
.podium.card { width: 358px; height: 372px; border-radius: 14px; }
.podium.card .ppanel { left: 13px; right: 13px; }
.podium .scene { position: absolute; inset: 0; display: block; }
.podium .phead { position: absolute; left: 22px; right: 22px; top: 22px; }
.podium .ptitle { font-size: 22px; font-weight: 800; font-stretch: 95%; line-height: 1.1; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
.podium .ptitle.two { font-size: 18.5px; }
.podium .psub { margin-top: 4px; font-size: 12.5px; font-weight: 700; }
.podium .ppanel { position: absolute; left: 14px; right: 14px; bottom: 14px; background: rgba(var(--panel, 15,30,44), .86); color: var(--pfg, #fff); border-radius: 14px; padding: 6px 12px 0; }
.podium .prank { height: 26px; display: grid; grid-template-columns: 30px minmax(0, 1fr) auto; gap: 8px; align-items: center; border-bottom: 1px solid var(--pline); }
.podium.duo .prank { height: 36px; }
.podium .pos { font-size: 16px; line-height: 1; justify-self: start; }
.podium .pos::before { content: "#"; color: var(--psub); }
.podium .pos.sc::before { content: none; }
.podium .prank.gold .pos { background: #E3B341; color: #0F1E2C; padding: .08em .3em; margin-left: -.3em; border-radius: .35em; }
.podium .prank.gold .pos::before { color: inherit; opacity: .75; }
.podium .who { font-size: var(--nm, 12.5px); font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.podium .prank.gold .who, .podium .prank.gold .who2 { font-weight: 800; }
.podium .val { white-space: nowrap; display: grid; grid-template-columns: var(--vw, auto) var(--rw, auto); column-gap: var(--vg, 4px); align-items: baseline; }
.podium .val b { font-size: 18px; line-height: 1; justify-self: end; }
.podium .val small { font-size: 10.5px; font-weight: 600; color: var(--psub); justify-self: start; }
.podium .psig, .poster .lk .psig { height: 26px; display: flex; align-items: center; justify-content: space-between; gap: 10px; }
.podium .wmk, .poster .lk .wmk { display: flex; align-items: center; gap: 5px; font-size: 10.5px; font-weight: 800; font-stretch: 125%; line-height: 1; white-space: nowrap; }
.podium .wmk svg, .poster .lk .wmk svg { width: 12px; height: 12px; display: block; flex: none; }
.podium .facts, .poster .lk .facts { min-width: 0; font-size: 9.5px; font-weight: 500; color: var(--psub); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.podium.story .phead { top: 98px; }
.podium.story .ptitle { font-size: 27px; }
.podium.story .ptitle.two { font-size: 23px; }
.podium.story .psub { margin-top: 6px; font-size: 15px; }
.podium.story .ppanel { bottom: 84px; }
.podium.story .prank { height: 42px; grid-template-columns: 38px minmax(0, 1fr) auto; gap: 10px; }
.podium.story.duo .prank { height: 54px; }
.podium.story .pos { font-size: 21px; }
.podium.story .who, .podium.story .who2 { font-size: var(--nm, 15px); }
.podium.story .val b { font-size: 24px; }
.podium.story .val small { font-size: 12.5px; }
.podium.story .psig, .poster .lk.story .psig { height: 34px; }
.podium .safe, .poster .lk .safe { display: none; }
.doc .podium .safe, .doc .poster .lk .safe { display: block; position: absolute; left: 0; right: 0; height: 84px; pointer-events: none; background: repeating-linear-gradient(135deg, transparent 0 7px, rgba(127,127,127,.32) 7px 8px); }
.doc .podium .safe.t, .doc .poster .lk .safe.t { top: 0; border-bottom: 1px dashed var(--hfg, #fff); }
.doc .podium .safe.b, .doc .poster .lk .safe.b { bottom: 0; border-top: 1px dashed var(--hfg, #fff); }
.podium .val.gg-bk { display: block; font-size: 13.5px; font-weight: 800; font-stretch: 88%; color: var(--pfg); }
.podium.story .val.gg-bk { font-size: 17px; }
.podium .val.gg-bk.g, .poster .lk .prow .pt.gg-bk.g { font-weight: 600; color: var(--psub); }
```

## `InstallStep`

Langkah pasang di iPhone.

Kelas hi-fi: `.install-step`  
Dipakai di frame: 01i

```css
.install-step { display: grid; grid-template-columns: 36px minmax(0, 1fr); gap: 12px; align-items: center; font-size: 16px; }
.install-step .no { width: 36px; height: 36px; border-radius: 10px; background: var(--paper); display: grid; place-items: center; font-size: 18px; color: var(--ink-2); }
.install-step .chipi { display: inline-flex; vertical-align: -5px; width: 26px; height: 26px; border-radius: 7px; background: var(--paper); place-items: center; color: var(--court); margin: 0 2px; }
```

## `ClubScore`

Skor klub Sparing: dua baris (bola · nama · Total Point · selisih · match menang), klub pertama di atas.

Kelas hi-fi: `.clubscore`  
Dipakai di frame: 13k, 13l, 13m, 13n, 13o, 13p, 14h, 14i, 14j, 14k, 14l, 14m, 14n, 14p, 14s, 14t, 14u, 15a, 15b, 15c, 15d, 15e, 15f, 15g, 15h, 15i, 15j, 15k, 15l, 15m, 15n, 15o, 15p, 15s, 15t, 15z1, 15z2, 15z3, 15z4, 17k, 17l, 17m, 17n

```css
.clubscore { background: var(--ink); color: #fff; border-radius: 12px; padding: 2px 16px; flex: none; }
.clubscore .cs { display: grid; grid-template-columns: 10px minmax(0, 1fr) auto 44px; column-gap: 10px; align-items: center; height: 40px; }
.clubscore .cs + .cs { border-top: 1px solid rgba(255,255,255,.1); }
.clubscore .w { width: 10px; height: 10px; border-radius: 50%; }
.clubscore .cs.lead .w { background: var(--ball); }
.clubscore .nm { font-size: 17px; font-weight: 700; min-width: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.clubscore .tp { font-size: 13px; color: rgba(255,255,255,.66); white-space: nowrap; font-variant-numeric: tabular-nums; }
.clubscore .sc { font-size: 30px; line-height: 1; text-align: right; }
.clubscore-wrap { padding: 0 16px 12px; flex: none; }
```

## `LiveTag`

Tag "Live" / "Offline" pengganti ⋯ di Jadwal penonton.

Kelas hi-fi: `.livetag`  
Dipakai di frame: 12h, 12i, 12m, 15z4, 24f, 24g, 24h, 24i, 24j, 24k, 24l, 24m, 24n, 24p, 24q, 24r, 24t, 24u, 24v, 24w, 24x, 24z, 24aa, 24ac, 24ad, 24ae, 24ag, 24ah, 24ai, 24ao, 24ap, 24aq, 24ar, 24at, 24au, 24av, 24bb, 24bc, 24be

```css
.livetag { display: inline-flex; align-items: center; gap: 6px; height: 30px; padding: 0 11px; border-radius: 15px; background: var(--card); font-size: 13px; font-weight: 700; color: var(--ink); flex: none; margin-right: 4px; white-space: nowrap; }
.livetag i { width: 7px; height: 7px; border-radius: 50%; background: var(--ball); box-shadow: 0 0 0 1px var(--ball-edge); }
.livetag.off { color: var(--ink-3); }
.livetag.off i { background: #B3BEC8; box-shadow: none; }
```

## `LiveScoreSheet`

Link penonton di sheet Live score.

Kelas hi-fi: `.url`  
Dipakai di frame: 12c, 12d, 12e, 12q, 24f, 24n, 24r

```css
.url { font-size: 15px; font-weight: 600; line-height: 1.35; overflow-wrap: break-word; }
```

## `LiveScreen`

Halaman penonton: memuat / live tidak ditemukan.

Kelas hi-fi: `.centermsg`  
Dipakai di frame: 12n, 12o, 12p, 12r

```css
.centermsg { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; padding: 0 32px 80px; text-align: center; }
.centermsg h2 { margin: 0; font-size: 21px; font-weight: 800; font-stretch: 95%; }
```

## Semantics (label aksesibilitas)

PATCH 3.8.1 (keputusan 110–112; A-11, B-4, C-5). Label dibentuk dari data yang sama dengan teks di layar; angka di kolom contoh hanya pola. Sumber: hi-fi → Komponen → "Label aksesibilitas → `Semantics`" (`#semantics`).

| Komponen | Label (contoh) | Flag |
|---|---|---|
| `.icbtn` → `MabarIconButton` | "Kembali" · "Menu" · "Klasemen" · "Pemain, 10 aktif" (jumlah di tombol ikut dibaca) | `button: true` |
| `.team .w.swap` ikon tukar | "Tukar pemain <tim>" | `button: true`; area 44 × 42 (keputusan 48–57) |
| `.tabs` → `RoundTabs` | "R3, berjalan" · "R4, terkunci" | Tab terkunci tetap bisa diketuk |
| `.bug` → `MatchScoreRow` | Tim: "Andi P · Budi S, menang, 6" · strip court: "Court 1, sisa 1 jam 15 menit" | Status menang dibaca, bukan dari warna/bola |
| `.stepper` | "Kurangi durasi, 15 menit" · "Tambah durasi" | `button: true` |
| `.swatch` warna court (03k) | "Warna 2, terpilih" | `selected` |
| `.modes` → `ModePicker`, tile olahraga | Nama mode / olahraga | `selected: true` di yang terpilih |
| `.board` → `ScoreBoard` kotak skor | "Skor Eko M & Fajar K, 6, dipilih" | `selected` di kotak aktif |
| `.keypad` | Angka, "Hapus", "Kotak berikutnya", "Simpan skor" | Tombol mati `enabled: false` |
| `.feedback`, `.feedback.err`, `.toast` → `MabarToast` | Teks pesannya | `liveRegion: true` |
| `.rank .rrow` → `StandingTable` | "Peringkat 1, Andi P, main 3, 3 menang 0 kalah 0 seri, selisih +12, 42 poin" | Satu baris dibaca utuh |
| `.hist` riwayat Detail | Diawali "Menang" / "Kalah" / "Seri" / "WO" | — |
| `.livetag` → `LiveTag` | "Live" · "Offline · 19.48" | `liveRegion: true` |
| `.clubscore` → `ClubScore` | "PB Garuda 6, Matcha Club 4, PB Garuda unggul" · seri: "… seri" | Satu label untuk seluruh papan |
| `.bagan .m` → `KnockoutBracket` | "SF1, Round 7, Court 1. A1 Andi dan Budi 6, menang. B2 Maya dan Nanda 4" · slot kosong: "Pemenang SF1, belum ada" | `MergeSemantics` per kartu; `.lines` `ExcludeSemantics`; kartu yang bisa diisi `button: true`, terkunci `enabled: false`; bagan geser `customSemanticsActions` "Geser ke Final" |
| `.pr.gg-pick .chip` chip grup | "Andi · Budi ke Grup A" | `button: true`, `selected`, `inMutuallyExclusiveGroup: true` |
| `.opt` Pilih A1/A2 | Value "A1" | `selected` |
| Poster Bagikan | Caption = teks pengganti (sudah ada) | — |

## Pemisah nama dan label

PATCH 3.9.0 (keputusan 120, B-22). Satu konteks memakai satu pemisah; kode tidak mencampur. Sumber: hi-fi → Komponen → "Pemisah nama dan label" (`#pemisah`).

- **"·" di label**: pasangan di baris match, judul Detail, opsi WO, subjudul app bar ("Andi P · Budi S", "Padel · Mixed · Americano 21").
- **"&" di kalimat**: pasangan di dalam kalimat dan label Semantics ("Eko M & Fajar K menang 6–4").
- **"+" di poster**: pasangan di poster Bagikan (keputusan 77, 79).
- **" - " hanya di nama format "Group - Playoff"** (keputusan 127): strip biasa berspasi, bagian dari nama, bukan pemisah pasangan; di subjudul tetap dipisah "·" dari bagian lain ("Padel · Group - Playoff").
