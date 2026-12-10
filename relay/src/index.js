// Relay live score Match Addict (PRD §13, design/spec/logic.md §11) + Co-host 3.11 (logic.md §22.3, R1–R18). HP host
// mengirim seluruh turnamen (JSON TournamentCodec) setiap kali berubah; penonton mengambil salinan terakhirnya. Tanpa
// database: satu Durable Object per kode live yang hanya memegang satu nilai, dan nilai itu terhapus sendiri 3 hari
// setelah kiriman terakhir. Durable Object dipakai (bukan KV) karena bacaannya langsung konsisten; KV bisa basi sampai
// 60 detik.
//
// R1  POST   /live                          isi = turnamen → 201 {code, token, gen}
// R2  POST   /live?cohost=1                 live baru + Co-host 1 + PIN → 201 {code, token, gen, cohost, rev, meta}
// R3/R4 GET  /live/:code?since=rev[&m=meta] → 200 amplop · 204 belum berubah · 404
// R5–R8 PUT  /live/:code                    host tanpa If-Match = takeover · host/co-host dengan If-Match = bersyarat
// R12 DELETE /live/:code                    host → 204 (semua dihapus)
// R9  POST   /live/:code/cohosts            host: undang → 201 {slot, token, pin, rev, meta, gen}
// R11 DELETE /live/:code/cohosts            host: cabut semua → 200 amplop
// R10 DELETE /live/:code/cohosts/(1|2)      host: cabut satu → 200 amplop
// R15 DELETE /live/:code/cohosts/self       co-host T.S: keluar → 200 amplop
// R13 POST   /live/:code/cohosts/pin        co-host T: {pin, app, active} → 200 {session, slot}
// R14 POST   /live/:code/cohosts/hello      co-host T.S: {app, active} → 204
// R16 POST   /live/:code/handover           host: {slot} → 202 {meta}
// R17 POST   /live/:code/handover/claim     co-host T.S + If-Match: {tokenHash} → 200 {rev, meta, hostKey}
// R18 POST   /live/:code/handover/decline   co-host T.S: {reason} → 204
//
// Semua handler DO atomik (I-CH8): body, parse, SHA-256, dan acak dikerjakan sebelum `storage.get`; sesudahnya hanya
// cek sinkron lalu satu `put`. `await` non-storage di antaranya membuka input gate DO dan dua permintaan paralel bisa
// sama-sama melihat nilai lama (tulisan hilang, hitungan PIN turun).

const ALPHABET = '23456789ABCDEFGHJKMNPQRSTUVWXYZ'; // tanpa 0/O dan 1/I/L supaya tidak tertukar saat dibaca orang
const CODE = /^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$/;
const HEX64 = /^[0-9a-f]{64}$/;
const T20 = '[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{20}';
const COHOST_TOKEN = new RegExp(`^${T20}$`);
const COHOST_SESSION = new RegExp(`^(${T20})\\.(${T20})$`);
const VERSION = /^\d+\.\d+\.\d+$/;
const PIN = /^\d{4}$/;
const IF_MATCH = /^"(\d{1,15})"$/;

const MAX_BYTES = 256 * 1024; // 32 pemain, puluhan round ±50 KB
const SMALL_BYTES = 512; // R13, R14, R16–R18: body hanya beberapa kunci
const TTL_MS = 3 * 24 * 60 * 60 * 1000;
const SESSION_MS = 24 * 60 * 60 * 1000; // keputusan 178 (1)
const HANDOVER_MS = 20 * 1000;
const MAX_FAILS = 5;
const MAX_SESSIONS = 4;
const SLOTS = [1, 2];
const SMALL_ROUTES = new Set(['pin', 'hello', 'handover', 'claim', 'decline']);

// Isinya memang publik (siapa saja yang punya link boleh membaca), jadi semua origin boleh; menulis butuh token.
// no-store di semua jawaban: jawaban R1/R2/R9/R13 berisi token, PIN, dan sesi; amplop tidak boleh basi dari cache.
const HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type, If-Match',
  'Access-Control-Max-Age': '86400',
  'Cache-Control': 'no-store',
};

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') return withHeaders(reply(204));
    const url = new URL(request.url);
    const parts = url.pathname.split('/').filter(Boolean);
    const name = route(request.method, parts);
    if (typeof name === 'number') return withHeaders(reply(name));
    if (name === 'create') return withHeaders(await create(request, env, url.searchParams.get('cohost') === '1'));

    // Body dibaca terbatas di sini supaya DO tidak pernah membaca stream publik (security #6).
    let body;
    if (request.method === 'POST' || request.method === 'PUT') {
      body = await readBody(request, SMALL_ROUTES.has(name) ? SMALL_BYTES : MAX_BYTES);
      if (body instanceof Response) return withHeaders(body);
    }
    // Hanya header yang dipakai DO yang diteruskan; header internal (`X-Token-Hash`) tidak pernah dari klien.
    const headers = new Headers();
    for (const key of ['Authorization', 'If-Match']) {
      const value = request.headers.get(key);
      if (value !== null) headers.set(key, value);
    }
    const stub = env.LIVE.get(env.LIVE.idFromName(parts[1]));
    return withHeaders(await stub.fetch(url.toString(), { method: request.method, headers, body }));
  },
};

/**
 * Daftar rute tetap (I-CH9): nama handler, atau 404/405. Dipakai Worker dan DO, jadi `POST /live/:code` publik tidak
 * pernah sampai ke jalur pembuat DO.
 */
function route(method, parts) {
  if (parts[0] !== 'live' || parts.length > 4) return 404;
  const allow = (byMethod) => (Object.hasOwn(byMethod, method) ? byMethod[method] : 405);
  if (parts.length === 1) return allow({ POST: 'create' });
  if (!CODE.test(parts[1])) return 404;
  const [, , a, b] = parts;
  if (parts.length === 2) return allow({ GET: 'get', PUT: 'put', DELETE: 'remove' });
  if (parts.length === 3) {
    if (a === 'cohosts') return allow({ POST: 'invite', DELETE: 'revokeAll' });
    if (a === 'handover') return allow({ POST: 'handover' });
    return 404;
  }
  if (a === 'cohosts' && (b === '1' || b === '2')) return allow({ DELETE: 'revoke' });
  if (a === 'cohosts' && b === 'self') return allow({ DELETE: 'leave' });
  if (a === 'cohosts' && b === 'pin') return allow({ POST: 'pin' });
  if (a === 'cohosts' && b === 'hello') return allow({ POST: 'hello' });
  if (a === 'handover' && b === 'claim') return allow({ POST: 'claim' });
  if (a === 'handover' && b === 'decline') return allow({ POST: 'decline' });
  return 404;
}

/** R1/R2: kode acak (diulang kalau sudah dipakai) + token yang hanya dipegang HP host. */
async function create(request, env, cohost) {
  const body = await readBody(request, MAX_BYTES);
  if (body instanceof Response) return body;
  if (!parsePayload(body)) return reply(400);
  const token = randomHex(32);
  const tokenHash = await sha256(token);
  for (let attempt = 0; attempt < 5; attempt++) {
    const code = randomChars(6);
    const stub = env.LIVE.get(env.LIVE.idFromName(code));
    const res = await stub.fetch(`https://live/create${cohost ? '?cohost=1' : ''}`, {
      method: 'POST',
      headers: { 'X-Token-Hash': tokenHash },
      body,
    });
    if (res.status === 201) {
      const made = await res.json();
      const extra = cohost ? { cohost: made.cohost, rev: 1, meta: 1 } : {};
      return json({ code, token, gen: made.gen, ...extra }, 201);
    }
    if (res.status !== 409) return res;
  }
  return reply(503);
}

export class LiveTournament {
  constructor(state) {
    this.storage = state.storage;
  }

  async fetch(request) {
    const url = new URL(request.url);
    // Satu-satunya jalan membuat DO: URL internal dari create() Worker (I-CH9).
    if (url.pathname === '/create') return request.method === 'POST' ? this.create(request, url) : reply(404);
    const name = route(request.method, url.pathname.split('/').filter(Boolean));
    if (typeof name === 'number' || name === 'create') return reply(404);
    return this[name](request, url);
  }

  async create(request, url) {
    const tokenHash = request.headers.get('X-Token-Hash') ?? '';
    const payload = parsePayload(await request.text());
    if (!payload || !HEX64.test(tokenHash)) return reply(400);
    const gen = randomHex(8);
    const invite = url.searchParams.get('cohost') === '1' ? await newInvite() : null;
    const now = Date.now();
    if (await this.load(now)) return reply(409);
    // R1 juga menulis hostApp/tid/at (sama dengan R2), supaya R7 tidak bergantung pada tulisan host berikutnya.
    await this.save(
      {
        tokenHash,
        meta: invite ? 1 : 0,
        gen,
        cohosts: invite ? [entryOf(invite, 1)] : [],
        ...hostWrite({ rev: 0 }, payload, now),
      },
      now,
      true,
    );
    return json({ gen, cohost: invite ? { slot: 1, token: invite.token, pin: invite.pin } : undefined }, 201);
  }

  /** R3/R4. */
  async get(request, url) {
    const since = url.searchParams.get('since');
    const m = url.searchParams.get('m');
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    // Penonton mengecek tiap 10 detik; yang belum berubah cukup dijawab kosong. Host/co-host juga melihat `meta`.
    if (since === String(live.rev) && (m === null || m === String(live.meta ?? 0))) return reply(204);
    return json(envelope(live, now));
  }

  /** R5–R8. */
  async put(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const ifMatch = request.headers.get('If-Match');
    if (cred.kind !== 'host' && ifMatch === null) return reply(428);
    const expected = ifMatch === null ? null : parseIfMatch(ifMatch);
    if (expected === undefined) return reply(400);
    const payload = parsePayload(await request.text());
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);

    if (cred.kind === 'host') {
      if (!same(cred.hash, live.tokenHash)) return reply(403);
      if (!payload) return reply(400);
      if (expected === null) {
        // R5 takeover (I-CH5): satu-satunya jalan host 3.10, jadi jawabannya tetap 204.
        const had = cohostsOf(live).length > 0 || pending(live, now) !== null;
        const next = { ...live, ...hostWrite(live, payload, now), cohosts: [], handover: null };
        if (had) next.meta = (live.meta ?? 0) + 1;
        await this.save(next, now, true);
        return reply(204);
      }
      if (expected !== live.rev) return json(envelope(live, now), 412);
      const next = { ...live, ...hostWrite(live, payload, now) };
      await this.save(next, now, true);
      return json({ rev: next.rev, at: now });
    }

    // R7: urutan cek persis tabel 22.3 (413 sudah di Worker).
    const entry = findCoHost(live, cred, now, true);
    if (entry instanceof Response) return entry;
    if (!payload || payload.app === null) return reply(400);
    if (!live.hostApp || !live.tid) return reason(409, 'tournament');
    if (majorMinor(payload.app) !== majorMinor(live.hostApp)) return reason(409, 'version');
    if (payload.tid !== live.tid) return reason(409, 'tournament');
    if (expected !== live.rev) return json(envelope(live, now), 412);
    const next = {
      ...withEntry(live, { ...entry, sess: liveSessions(entry, now) }),
      rev: live.rev + 1,
      payload: payload.text,
      by: entry.slot,
      at: now,
    };
    await this.save(next, now, true);
    return json({ rev: next.rev, at: now });
  }

  /** R12. */
  async remove(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(204);
    if (!isHost(live, cred)) return reply(403);
    await this.storage.deleteAlarm();
    await this.storage.deleteAll();
    return reply(204);
  }

  /** R9. */
  async invite(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const text = await request.text();
    const payload = text === '' ? null : parsePayload(text);
    // Dua calon token: id 4 huruf wajib unik, dan acak tidak boleh terjadi sesudah storage.get.
    const candidates = [await newInvite(), await newInvite()];
    const gen = randomHex(8);
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    if (!isHost(live, cred)) return reply(403);
    const list = cohostsOf(live);
    const slot = SLOTS.find((s) => !list.some((e) => e.slot === s)); // entri dead tetap mengisi slot
    if (slot === undefined) return reason(409, 'full');
    if (list.length === 0 && !payload) return reply(400);
    const invite = candidates.find((c) => !list.some((e) => e.id === c.id));
    if (!invite) return reply(503);
    let next = {
      ...live,
      cohosts: [...list, entryOf(invite, slot)].sort((x, y) => x.slot - y.slot),
      meta: (live.meta ?? 0) + 1,
      gen: live.gen ?? gen,
    };
    // Belum ada co-host: payload ditulis seperti R5, supaya hostApp/tid pasti ada untuk R7.
    if (list.length === 0) next = { ...next, ...hostWrite(live, payload, now) };
    await this.save(next, now, true);
    return json({ slot, token: invite.token, pin: invite.pin, rev: next.rev, meta: next.meta, gen: next.gen }, 201);
  }

  /** R10. */
  async revoke(request, url) {
    // Sama dengan route(): garis miring di akhir tidak boleh membuat slot 0.
    const slot = Number(url.pathname.split('/').filter(Boolean)[3]);
    return this.revokeWhere(request, (e) => e.slot === slot, slot);
  }

  /** R11. */
  async revokeAll(request) {
    return this.revokeWhere(request, () => true, null);
  }

  async revokeWhere(request, drop, slot) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    if (!isHost(live, cred)) return reply(403);
    const next = {
      ...live,
      cohosts: cohostsOf(live).filter((e) => !drop(e)),
      handover: slot === null || live.handover?.slot === slot ? null : (live.handover ?? null),
      meta: (live.meta ?? 0) + 1,
    };
    await this.save(next, now, true);
    return json(envelope(next, now));
  }

  /** R13. Hitungan salah atomik per link (I-CH7): pinHash dihitung sebelum storage.get. */
  async pin(request) {
    const cred = await credential(request);
    if (cred.kind !== 'cohost') return reply(401);
    const body = parseObject(await request.text());
    const valid = body !== null && typeof body.pin === 'string' && PIN.test(body.pin) && validReport(body);
    const pinHash = valid ? await sha256(`${cred.token}:${body.pin}`) : null;
    const session = randomChars(20);
    const sessionHash = await sha256(session);
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    const entry = cohostsOf(live).find((e) => e.id === cred.id && same(e.hash, cred.hash));
    if (!entry) return reason(403, 'revoked');
    if (entry.dead) return reason(410, 'dead');
    if (!valid) return reply(400); // tidak dihitung

    if (same(pinHash, entry.pinHash)) {
      // Sesi tertua dibuang kalau lewat 4; PIN benar tidak mengubah fails.
      const sess = [...liveSessions(entry, now), { h: sessionHash, exp: now + SESSION_MS }].slice(-MAX_SESSIONS);
      const changed = !entry.ready || entry.app !== body.app || entry.active !== body.active;
      const next = withEntry(live, { ...entry, sess, ready: true, app: body.app, active: body.active });
      if (changed) next.meta = (live.meta ?? 0) + 1;
      await this.save(next, now, false);
      return json({ session, slot: entry.slot });
    }
    const fails = (entry.fails ?? 0) + 1;
    if (fails >= MAX_FAILS) {
      const next = withEntry(live, { ...entry, fails, dead: true, sess: [] });
      if (live.handover?.slot === entry.slot) next.handover = null;
      next.meta = (live.meta ?? 0) + 1;
      await this.save(next, now, false);
      return reason(410, 'dead');
    }
    await this.save(withEntry(live, { ...entry, fails }), now, false);
    return json({ left: MAX_FAILS - fails }, 401);
  }

  /** R14. */
  async hello(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const body = parseObject(await request.text());
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    const entry = findCoHost(live, cred, now, true);
    if (entry instanceof Response) return entry;
    if (body === null || !validReport(body)) return reply(400);
    if (entry.app !== body.app || entry.active !== body.active) {
      const next = withEntry(live, { ...entry, sess: liveSessions(entry, now), app: body.app, active: body.active });
      next.meta = (live.meta ?? 0) + 1;
      await this.save(next, now, false);
    }
    return reply(204);
  }

  /** R15. */
  async leave(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    const entry = findCoHost(live, cred, now, true);
    if (entry instanceof Response) return entry;
    const next = {
      ...live,
      cohosts: cohostsOf(live).filter((e) => e.slot !== entry.slot),
      handover: live.handover?.slot === entry.slot ? null : (live.handover ?? null),
      meta: (live.meta ?? 0) + 1,
    };
    await this.save(next, now, false);
    return json(envelope(next, now));
  }

  /** R16. */
  async handover(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const body = parseObject(await request.text());
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    if (!isHost(live, cred)) return reply(403);
    if (body === null || !SLOTS.includes(body.slot)) return reply(400);
    const entry = cohostsOf(live).find((e) => e.slot === body.slot);
    if (!entry) return reason(409, 'gone');
    if (entry.dead) return reason(409, 'dead');
    if (!entry.ready) return reason(409, 'notReady');
    if (!entry.app || !live.hostApp || majorMinor(entry.app) !== majorMinor(live.hostApp)) {
      return reason(409, 'version');
    }
    if (entry.active) return reason(409, 'active');
    const meta = (live.meta ?? 0) + 1;
    const handover = { slot: entry.slot, until: now + HANDOVER_MS };
    await this.save({ ...live, handover, declined: null, meta }, now, false);
    return json({ meta }, 202);
  }

  /** R17. Satu put: kunci host berganti dan slot penerima hilang bersamaan (I-CH6). */
  async claim(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const ifMatch = request.headers.get('If-Match');
    if (ifMatch === null) return reply(428);
    const body = parseObject(await request.text());
    if (body === null || typeof body.tokenHash !== 'string' || !HEX64.test(body.tokenHash)) return reply(400);
    const expected = parseIfMatch(ifMatch);
    if (expected === undefined) return reply(400);
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    // Prefiks sama dengan hostKey sekarang → host lama tidak akan tahu dirinya sudah diganti (security #4).
    if (body.tokenHash.slice(0, 8) === live.tokenHash.slice(0, 8)) return reply(400);
    const entry = findCoHost(live, cred, now, true);
    if (entry instanceof Response) return entry;
    if (pending(live, now)?.slot !== entry.slot) return reason(410, 'expired');
    if (expected !== live.rev) return json(envelope(live, now), 412);
    const next = {
      ...live,
      tokenHash: body.tokenHash,
      cohosts: cohostsOf(live).filter((e) => e.slot !== entry.slot),
      handed: entry.slot,
      handover: null,
      meta: (live.meta ?? 0) + 1,
    };
    // updatedAt/alarm tidak disentuh: umur live dihitung dari kiriman terakhir, bukan dari serah.
    await this.save(next, now, false);
    return json({ rev: next.rev, meta: next.meta, hostKey: next.tokenHash.slice(0, 8) });
  }

  /** R18. */
  async decline(request) {
    const cred = await credential(request);
    if (cred.kind === 'none') return reply(401);
    const body = parseObject(await request.text());
    const now = Date.now();
    const live = await this.load(now);
    if (!live) return reply(404);
    const entry = findCoHost(live, cred, now, true);
    if (entry instanceof Response) return entry;
    if (body === null || (body.reason !== 'active' && body.reason !== 'invalid')) return reply(400);
    if (pending(live, now)?.slot !== entry.slot) return reason(410, 'expired');
    const next = {
      ...withEntry(live, { ...entry, active: body.reason === 'active' ? true : entry.active }),
      handover: null,
      declined: { slot: entry.slot, reason: body.reason },
      meta: (live.meta ?? 0) + 1,
    };
    await this.save(next, now, false);
    return reply(204);
  }

  /** Alarm bisa terlambat, jadi umur data juga dicek saat dibaca (hanya operasi storage, I-CH8). */
  async load(now) {
    const live = await this.storage.get('live');
    if (live && now - live.updatedAt > TTL_MS) {
      await this.storage.deleteAlarm();
      await this.storage.deleteAll();
      return undefined;
    }
    return live;
  }

  /**
   * Satu put. `touch` = tulisan payload atau undang/cabut host: umur 3 hari mulai lagi. R13–R18 tidak menyentuhnya
   * (19.5: umur dihitung dari kiriman terakhir).
   */
  async save(next, now, touch) {
    if (!touch) return this.storage.put('live', next);
    await this.storage.put('live', { ...next, updatedAt: now });
    await this.storage.setAlarm(now + TTL_MS);
  }

  async alarm() {
    await this.storage.deleteAll();
  }
}

/** Kunci tulisan host (R1, R2, R5, R6, R9 dengan payload). hostApp/tid null kalau payload tidak memuatnya. */
function hostWrite(live, payload, now) {
  return { rev: live.rev + 1, payload: payload.text, by: 0, at: now, hostApp: payload.app, tid: payload.tid };
}

/** Amplop baca (22.3): tanpa until, hash, pinHash, fails, sess. */
function envelope(live, now) {
  const handover = pending(live, now);
  return {
    rev: live.rev,
    payload: live.payload,
    meta: live.meta ?? 0,
    gen: live.gen ?? null,
    cohosts: cohostsOf(live).map(({ slot, id, dead, ready, app, active }) => ({ slot, id, dead, ready, app, active })),
    hostApp: live.hostApp ?? null,
    hostKey: live.tokenHash.slice(0, 8),
    by: live.by ?? 0,
    // DO 3.10 tidak punya `at`; di sana updatedAt hanya berubah oleh tulisan payload, jadi nilainya sama.
    at: live.at ?? live.updatedAt,
    handover: handover ? { slot: handover.slot } : null,
    handed: live.handed ?? null,
    declined: live.declined ?? null,
  };
}

function cohostsOf(live) {
  return live.cohosts ?? [];
}

function pending(live, now) {
  return live.handover && live.handover.until > now ? live.handover : null;
}

function withEntry(live, entry) {
  return { ...live, cohosts: cohostsOf(live).map((e) => (e.slot === entry.slot ? entry : e)) };
}

function liveSessions(entry, now) {
  return (entry.sess ?? []).filter((s) => s.exp > now);
}

function isHost(live, cred) {
  return cred.kind === 'host' && same(cred.hash, live.tokenHash);
}

/** Cek R7 sampai sesi: token aktif (403 revoked) → dead (403) → sesi (401 pin). Hasil = entri atau jawaban. */
function findCoHost(live, cred, now, needSession) {
  if (cred.kind === 'host') return reply(403);
  const entry = cohostsOf(live).find((e) => e.id === cred.id && same(e.hash, cred.hash));
  if (!entry) return reason(403, 'revoked');
  if (entry.dead) return reason(403, 'dead');
  if (needSession) {
    const ok = cred.kind === 'session' && liveSessions(entry, now).some((s) => same(s.h, cred.sessionHash));
    if (!ok) return reason(401, 'pin');
  }
  return entry;
}

/** Bentuk token menentukan pemiliknya (22.2): 64 hex = host, T = co-host tanpa sesi, T.S = co-host bersesi. */
async function credential(request) {
  const header = request.headers.get('Authorization') ?? '';
  if (!header.startsWith('Bearer ')) return { kind: 'none' };
  const value = header.slice(7);
  if (HEX64.test(value)) return { kind: 'host', hash: await sha256(value) };
  if (COHOST_TOKEN.test(value)) return { kind: 'cohost', ...(await coHostToken(value)) };
  const m = COHOST_SESSION.exec(value);
  if (m) return { kind: 'session', ...(await coHostToken(m[1])), sessionHash: await sha256(m[2]) };
  return { kind: 'none' };
}

async function coHostToken(token) {
  return { token, id: token.slice(0, 4), hash: await sha256(token) };
}

/** `"r"` → r; tanpa tanda kutip atau bukan angka → undefined (400). */
function parseIfMatch(value) {
  const m = IF_MATCH.exec(value.trim());
  return m ? Number(m[1]) : undefined;
}

async function newInvite() {
  const token = randomChars(20);
  const pin = randomPin();
  return { token, pin, id: token.slice(0, 4), hash: await sha256(token), pinHash: await sha256(`${token}:${pin}`) };
}

function entryOf(invite, slot) {
  return {
    slot,
    id: invite.id,
    hash: invite.hash,
    pinHash: invite.pinHash,
    fails: 0,
    dead: false,
    sess: [],
    ready: false,
    app: null,
    active: false,
  };
}

/**
 * Body dibaca terbatas (security #6): Content-Length > batas → 413 tanpa membaca; selain itu stream dibaca dan
 * berhenti begitu lewat batas. Tidak 411: HTTP/2 tidak mewajibkan Content-Length dan host 3.10 tidak boleh ditolak.
 */
async function readBody(request, limit) {
  const declared = request.headers.get('Content-Length');
  if (declared !== null && Number(declared) > limit) return reply(413);
  if (!request.body) return '';
  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel();
      return reply(413);
    }
    chunks.push(value);
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return new TextDecoder().decode(bytes);
}

/** Isi kiriman: JSON simpanan Match Addict (`schema` + `tournament`); null kalau bukan. */
function parsePayload(text) {
  const doc = parseObject(text);
  if (doc === null || typeof doc.schema !== 'number' || typeof doc.tournament !== 'object' || doc.tournament === null) {
    return null;
  }
  return {
    text,
    app: validVersion(doc.appVersion) ? doc.appVersion : null,
    tid: typeof doc.tournament.id === 'string' ? doc.tournament.id : null,
  };
}

function parseObject(text) {
  try {
    const value = JSON.parse(text);
    return typeof value === 'object' && value !== null && !Array.isArray(value) ? value : null;
  } catch {
    return null;
  }
}

/** Laporan HP co-host (R13/R14): versi app + bendera turnamen berjalan. */
function validReport(body) {
  return validVersion(body.app) && typeof body.active === 'boolean';
}

function validVersion(value) {
  return typeof value === 'string' && value.length <= 20 && VERSION.test(value);
}

function majorMinor(version) {
  return version.split('.').slice(0, 2).join('.');
}

/** Bandingan hash hex waktu-konstan (S7). */
function same(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string' || a.length !== b.length) return false;
  const encoder = new TextEncoder();
  return crypto.subtle.timingSafeEqual(encoder.encode(a), encoder.encode(b));
}

/** Huruf alfabet kode tanpa bias: byte ≥ 248 (8 × 31) dibuang. */
function randomChars(length) {
  let out = '';
  while (out.length < length) {
    for (const b of crypto.getRandomValues(new Uint8Array(length * 2))) {
      if (b < 248 && out.length < length) out += ALPHABET[b % ALPHABET.length];
    }
  }
  return out;
}

/** PIN 4 angka tanpa bias: Uint16 ≥ 60.000 dibuang, lalu mod 10.000. */
function randomPin() {
  for (;;) {
    for (const v of crypto.getRandomValues(new Uint16Array(8))) {
      if (v < 60000) return String(v % 10000).padStart(4, '0');
    }
  }
}

function randomHex(bytes) {
  return Array.from(crypto.getRandomValues(new Uint8Array(bytes)), (b) => b.toString(16).padStart(2, '0')).join('');
}

async function sha256(text) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('');
}

function json(value, status = 200) {
  return new Response(JSON.stringify(value), { status, headers: { 'Content-Type': 'application/json' } });
}

function reason(status, value) {
  return json({ reason: value }, status);
}

function reply(status) {
  return new Response(null, { status });
}

function withHeaders(response) {
  const res = new Response(response.body, response);
  for (const [k, v] of Object.entries(HEADERS)) res.headers.set(k, v);
  return res;
}
