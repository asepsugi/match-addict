#!/bin/sh
# Uji relay ujung ke ujung: alur live score 3.10 + co-host 3.11 (logic.md 22.3 R1–R18, data test 22.12).
# Lokal: `npm run dev` di terminal lain, lalu `npm run smoke`. Hasil deploy: `SMOKE_PROD=1 BASE=https://… npm run smoke`.
# Butuh curl + node (sudah ada karena wrangler); satu jeda 21 detik untuk serah kedaluwarsa (AC-CH28).
set -eu
BASE=${BASE:-http://127.0.0.1:8790}
# ±148 permintaan + banyak live sungguhan: ke produksi hanya kalau sengaja (kuota paket gratis).
case $BASE in *workers.dev*) [ "${SMOKE_PROD:-}" = 1 ] || { echo "BASE produksi: set SMOKE_PROD=1 kalau sengaja" >&2; exit 1; } ;; esac
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# call METODE PATH [argumen curl…] → $STATUS, $BODY, header di $TMP/head
call() {
  _m=$1
  _p=$2
  shift 2
  STATUS=$(curl -s -o "$TMP/body" -D "$TMP/head" -w '%{http_code}' -X "$_m" "$@" "$BASE$_p")
  BODY=$(cat "$TMP/body")
}
# Status saja, untuk permintaan paralel (tanpa variabel global).
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
fail() {
  echo "GAGAL $1"
  [ -n "${BODY:-}" ] && printf '      %.300s\n' "$BODY"
  exit 1
}
expect() { [ "$1" = "$2" ] && echo "ok   $3" || fail "$3: $1 (harus $2)"; }
# jv '.a.b' → nilai dari $BODY (objek → JSON)
jv() {
  printf '%s' "$BODY" | node -e '
    let s = ""; process.stdin.on("data", (d) => (s += d)).on("end", () => {
      const r = Function("v", "return v" + process.argv[1])(JSON.parse(s));
      process.stdout.write(r !== null && typeof r === "object" ? JSON.stringify(r) : String(r));
    });' "$1"
}
nostore() { grep -qi '^cache-control: no-store' "$TMP/head" && echo "ok   no-store $1" || fail "no-store $1"; }
sha() { node -e 'process.stdout.write(require("crypto").createHash("sha256").update(process.argv[1]).digest("hex"))' "$1"; }
hex64() { node -e 'process.stdout.write(require("crypto").randomBytes(32).toString("hex"))'; }
# Turnamen minimal: pl [appVersion] [tournament.id]
pl() { printf '{"schema":2,"appVersion":"%s","tournament":{"id":"%s"}}' "${1:-3.11.0}" "${2:-t1}"; }
wrong() { node -e 'process.stdout.write(String((Number(process.argv[1]) + Number(process.argv[2])) % 10000).padStart(4, "0"))' "$1" "$2"; }
revof() {
  call GET "/live/$1"
  jv .rev
}
# Status dua permintaan paralel ($TMP/p1, $TMP/p2), diurutkan.
pair() { printf '%s\n%s\n' "$(cat "$TMP/p1")" "$(cat "$TMP/p2")" | sort | tr -d '\n'; }
bearer() { echo "Authorization: Bearer $1"; }
J='Content-Type: application/json'

echo '--- 3.10: host tanpa co-host (R1, R3, R5, R12)'
call POST /live -d "$(pl 2.5.0)"
expect "$STATUS" 201 "R1 POST /live"
live=$(jv .code)
token=$(jv .token)
echo "$(jv .gen)" | grep -Eq '^[0-9a-f]{16}$' && echo "ok   R1 gen 16 hex" || fail "R1 gen"
expect "$(code "$BASE/live/$live")" 200 "GET baru"
expect "$(code "$BASE/live/$live?since=1")" 204 "GET belum berubah"
expect "$(code -X PUT -H "$(bearer "$token")" "$BASE/live/$live" -d "$(pl 2.5.0)")" 204 "PUT host 3.10 tanpa If-Match"
call GET "/live/$live?since=1"
expect "$(jv .rev)" 2 "GET rev 2"
expect "$(code -X PUT -H 'Authorization: Bearer salah' "$BASE/live/$live" -d "$(pl)")" 401 "PUT token bentuk lain"
expect "$(code -X PUT -H "$(bearer "$(hex64)")" "$BASE/live/$live" -d "$(pl)")" 403 "PUT token host salah"
expect "$(code -X PUT -H "$(bearer "$token")" "$BASE/live/$live" -d 'bukan json')" 400 "PUT bukan turnamen"
expect "$(code -X POST "$BASE/live" -d '{"tournament":{}}')" 400 "POST tanpa schema"
expect "$(code -X OPTIONS "$BASE/live/$live")" 204 "preflight CORS"
call OPTIONS "/live/$live" -H 'Access-Control-Request-Method: PUT' -H 'Access-Control-Request-Headers: if-match'
grep -i '^access-control-allow-headers:' "$TMP/head" | grep -qi 'if-match' && echo "ok   SEC-7 preflight If-Match" ||
  fail "SEC-7 preflight If-Match"

echo '--- SEC-6 ukuran'
# Chunked dipaksa HTTP/1.1: lewat HTTP/2 (produksi) curl menulis bingkai chunked ke dalam isi, jadi JSON-nya rusak.
head -c 307200 /dev/zero | tr '\0' 'a' >"$TMP/big"
node -e 'process.stdout.write(JSON.stringify({schema:2,appVersion:"2.5.0",tournament:{id:"t1",pad:"a".repeat(10000)}}))' >"$TMP/mid"
head -c 600 /dev/zero | tr '\0' 'a' >"$TMP/600"
expect "$(code -X PUT -H "$(bearer "$token")" --http1.1 -H 'Transfer-Encoding: chunked' --data-binary @"$TMP/big" "$BASE/live/$live")" 413 \
  "SEC-6 PUT chunked 300 KB"
expect "$(code -X PUT -H "$(bearer "$token")" --http1.1 -H 'Transfer-Encoding: chunked' --data-binary @"$TMP/mid" "$BASE/live/$live")" 204 \
  "SEC-6 PUT chunked 10 KB"
expect "$(code -X PUT -H "$(bearer "$token")" --data-binary @"$TMP/big" "$BASE/live/$live")" 413 \
  "SEC-6 / AC-CH17 PUT Content-Length 300 KB"
expect "$(code -X POST --http1.1 -H 'Transfer-Encoding: chunked' --data-binary @"$TMP/600" "$BASE/live/$live/cohosts/pin")" 413 \
  "SEC-6 R13 600 byte chunked"
expect "$(code -X POST --data-binary @"$TMP/600" "$BASE/live/$live/cohosts/pin")" 413 "SEC-6 R13 600 byte"
expect "$(code -X DELETE "$BASE/live/$live")" 401 "DELETE tanpa token"
expect "$(code -X DELETE -H "$(bearer "$token")" "$BASE/live/$live")" 204 "R12 DELETE"
expect "$(code "$BASE/live/$live")" 404 "GET setelah dihapus"
expect "$(code "$BASE/live/abc")" 404 "kode tidak sah"

echo '--- SEC-1 rute'
k=K7M2QX
expect "$(code "$BASE/live/$k")" 404 "SEC-1 GET $k belum ada"
expect "$(code -X POST "$BASE/live/$k" -d "$(pl)")" 405 "SEC-1 POST /live/:code"
expect "$(code -X POST -H "X-Token-Hash: $(sha "$(hex64)")" "$BASE/live/$k" -d "$(pl)")" 405 \
  "SEC-1 POST /live/:code + X-Token-Hash"
expect "$(code -X PATCH "$BASE/live/$k")" 405 "SEC-1 PATCH"
expect "$(code -X PUT "$BASE/live/$k/x" -d "$(pl)")" 404 "SEC-1 PUT /x"
expect "$(code -X POST "$BASE/live/$k/cohosts/3")" 404 "SEC-1 POST cohosts/3"
expect "$(code "$BASE/live/$k/handover")" 405 "SEC-1 GET handover"
expect "$(code "$BASE/live/$k")" 404 "SEC-1 tidak ada DO dibuat"

echo '--- AC-CH2 / SEC-5 / SEC-7: R2 undang saat live mati'
call POST '/live?cohost=1' -d "$(pl)"
expect "$STATUS" 201 "R2 POST /live?cohost=1"
nostore R2
L=$(jv .code)
H=$(jv .token)
gen=$(jv .gen)
expect "$(jv .cohost.slot),$(jv .rev),$(jv .meta)" "1,1,1" "R2 slot 1, rev 1, meta 1"
RT=$(jv .cohost.token)
RP=$(jv .cohost.pin)
echo "$RT" | grep -Eq '^[23456789A-HJKMNP-Z]{20}$' && echo "ok   R2 token 20 huruf" || fail "R2 token $RT"
echo "$RP" | grep -Eq '^[0-9]{4}$' && echo "ok   R2 PIN 4 angka" || fail "R2 PIN $RP"
call GET "/live/$L"
expect "$STATUS" 200 "R4 amplop"
nostore "GET 200"
expect "$(jv .gen),$(jv .hostApp),$(jv .hostKey),$(jv .by)" "$gen,3.11.0,$(sha "$H" | cut -c1-8),0" "amplop gen/hostApp/hostKey/by"
expect "$(jv '.cohosts[0].id'),$(jv '.cohosts[0].ready'),$(jv '.cohosts[0].dead')" "$(echo "$RT" | cut -c1-4),false,false" \
  "amplop entri slot 1"
echo "$BODY" | grep -Eq '"(hash|pinHash|fails|sess|until)"' && fail "amplop membocorkan rahasia" || echo "ok   amplop tanpa hash/pinHash/fails/sess/until"
expect "$(code "$BASE/live/$L?since=1&m=1")" 204 "R4 since+m sama → 204"
expect "$(code "$BASE/live/$L?since=1&m=0")" 200 "R4 meta beda → 200"
call POST "/live/$L/cohosts/pin" -H "$(bearer "$RT")" -d "{\"pin\":\"$RP\",\"app\":\"3.11.0\",\"active\":false}"
expect "$STATUS" 200 "R13 PIN benar"
nostore R13
RS=$(jv .session)
R="$RT.$RS"
expect "$(code -X PUT -H "$(bearer "$R")" -H 'If-Match: "1"' "$BASE/live/$L" -d "$(pl)")" 200 "SEC-5 R7 langsung setelah R2"

echo '--- AC-CH18 token co-host di rute host'
expect "$(code -X DELETE -H "$(bearer "$R")" "$BASE/live/$L")" 403 "AC-CH18 R12"
expect "$(code -X POST -H "$(bearer "$R")" "$BASE/live/$L/cohosts")" 403 "AC-CH18 R9"
expect "$(code -X DELETE -H "$(bearer "$R")" "$BASE/live/$L/cohosts/2")" 403 "AC-CH18 R10"
expect "$(code -X DELETE -H "$(bearer "$R")" "$BASE/live/$L/cohosts")" 403 "AC-CH18 R11"
expect "$(code -X PUT -H "$(bearer "$R")" "$BASE/live/$L" -d "$(pl)")" 428 "AC-CH18 R5/R8 tanpa If-Match"
expect "$(code -X POST -H "$(bearer "$R")" "$BASE/live/$L/handover" -d '{"slot":1}')" 403 "AC-CH18 / AC-CH30 R16"
expect "$(code -X PUT -H "$(bearer "$RT")" -H 'If-Match: "2"' "$BASE/live/$L" -d "$(pl)")" 401 "AC-CH18 R7 T tanpa sesi"
expect "$(code -X PUT -H "$(bearer "$RT.$RT")" -H 'If-Match: "2"' "$BASE/live/$L" -d "$(pl)")" 401 \
  "AC-CH18 R7 sesi salah"

echo '--- AC-CH16 versi + tournament.id (R7)'
call PUT "/live/$L" -H "$(bearer "$R")" -H 'If-Match: "2"' -d "$(pl 3.12.0)"
expect "$STATUS,$(jv .reason)" 409,version "AC-CH16 R7 3.12.0"
call PUT "/live/$L" -H "$(bearer "$R")" -H 'If-Match: "2"' -d "$(pl 3.11.0 t2)"
expect "$STATUS,$(jv .reason)" 409,tournament "R7 tournament.id lain"
call PUT "/live/$L" -H "$(bearer "$R")" -H 'If-Match: "1"' -d "$(pl)"
expect "$STATUS" 412 "R7 rev basi → 412"
nostore 412
expect "$(jv .rev)" 2 "412 membawa amplop"
call PUT "/live/$L" -H "$(bearer "$R")" -H 'If-Match: "2"' -d "$(pl 3.11.1)"
expect "$STATUS,$(jv .rev)" 200,3 "AC-CH16 R7 3.11.1"

echo '--- R9 undang slot 2, AC-CH11 penuh'
call POST "/live/$L/cohosts" -H "$(bearer "$H")"
expect "$STATUS,$(jv .slot),$(jv .gen),$(jv .rev)" "201,2,$gen,3" "R9 slot 2 tanpa body (payload tidak disentuh)"
nostore R9
BT=$(jv .token)
BP=$(jv .pin)
expect "$(code -X POST -H "$(bearer "$H")" "$BASE/live/$L/cohosts")" 409 "AC-CH11 R9 penuh"
call POST "/live/$L/cohosts/pin" -H "$(bearer "$BT")" -d "{\"pin\":\"$BP\",\"app\":\"3.11.0\",\"active\":false}"
expect "$STATUS" 200 "R13 Budi"
B="$BT.$(jv .session)"

echo '--- AC-CH7 19D / SEC-2 dua PUT If-Match sama'
r=$(revof "$L")
code -X PUT -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)" >"$TMP/p1" &
code -X PUT -H "$(bearer "$B")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)" >"$TMP/p2" &
wait
expect "$(pair)" 200412 "AC-CH7 Rina ‖ Budi → satu 200 + satu 412"
expect "$(revof "$L")" $((r + 1)) "AC-CH7 rev naik tepat 1"
r=$((r + 1))
code -X PUT -H "$(bearer "$H")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)" >"$TMP/p1" &
code -X PUT -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)" >"$TMP/p2" &
wait
expect "$(pair)" 200412 "SEC-2 host ‖ Rina → satu 200 + satu 412"
expect "$(revof "$L")" $((r + 1)) "SEC-2 rev naik tepat 1"

echo '--- R14 hello'
call GET "/live/$L"
m=$(jv .meta)
expect "$(code -X POST -H "$(bearer "$R")" "$BASE/live/$L/cohosts/hello" -d '{"app":"3.11.0","active":false}')" 204 "R14 sama"
call GET "/live/$L"
expect "$(jv .meta)" "$m" "R14 tanpa perubahan → meta tetap"
expect "$(code -X POST -H "$(bearer "$R")" "$BASE/live/$L/cohosts/hello" -d '{"app":"3.11.0","active":true}')" 204 "R14 active"
call GET "/live/$L"
expect "$(jv .meta),$(jv '.cohosts[0].active')" "$((m + 1)),true" "R14 berubah → meta + 1"
expect "$(code -X POST -H "$(bearer "$R")" "$BASE/live/$L/cohosts/hello" -d '{"app":"3.11","active":false}')" 400 "R14 app bukan versi"
expect "$(code -X POST -H "$(bearer "$R")" "$BASE/live/$L/cohosts/hello" -d '{"app":"3.11.0","active":false}')" 204 "R14 kembali"

echo '--- AC-CH22 19M R15 lepas sendiri'
r=$(revof "$L")
call DELETE "/live/$L/cohosts/self" -H "$(bearer "$B")"
expect "$STATUS,$(jv .rev),$(jv '.cohosts.length')" "200,$r,1" "AC-CH22 R15 → amplop, rev tetap, 1 co-host"
nostore R15
call POST "/live/$L/cohosts/pin" -H "$(bearer "$BT")" -d "{\"pin\":\"$BP\",\"app\":\"3.11.0\",\"active\":false}"
expect "$STATUS,$(jv .reason)" 403,revoked "AC-CH22 link Budi + PIN → revoked"

echo '--- AC-CH11 19G undang ulang slot 2, token lama mati'
call POST "/live/$L/cohosts" -H "$(bearer "$H")"
expect "$STATUS,$(jv .slot)" 201,2 "AC-CH11 undang ulang → slot 2"
B2T=$(jv .token)
B2P=$(jv .pin)
[ "$B2T" != "$BT" ] && echo "ok   AC-CH11 token baru" || fail "AC-CH11 token sama"
call PUT "/live/$L" -H "$(bearer "$B")" -H "If-Match: \"$r\"" -d "$(pl)"
expect "$STATUS,$(jv .reason)" 403,revoked "AC-CH11 token Budi lama → 403"
call POST "/live/$L/cohosts/pin" -H "$(bearer "$B2T")" -d "{\"pin\":\"$B2P\",\"app\":\"3.11.0\",\"active\":false}"
B2="$B2T.$(jv .session)"

echo '--- AC-CH10 R10 cabut slot 2'
call DELETE "/live/$L/cohosts/2" -H "$(bearer "$H")"
expect "$STATUS,$(jv '.cohosts.length')" 200,1 "AC-CH10 R10 → amplop"
nostore R10
call PUT "/live/$L" -H "$(bearer "$B2")" -H "If-Match: \"$r\"" -d "$(pl)"
expect "$STATUS,$(jv .reason)" 403,revoked "AC-CH10 Budi dicabut → 403"
expect "$(code -X PUT -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)")" 200 "AC-CH10 Rina tetap menulis"
expect "$(code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L/cohosts/2")" 200 "R10 idempoten"

echo '--- SEC-2 R7 ‖ R10'
call POST "/live/$L/cohosts" -H "$(bearer "$H")"
B3T=$(jv .token)
call POST "/live/$L/cohosts/pin" -H "$(bearer "$B3T")" -d "{\"pin\":\"$(jv .pin)\",\"app\":\"3.11.0\",\"active\":false}"
B3="$B3T.$(jv .session)"
r=$(revof "$L")
code -X PUT -H "$(bearer "$B3")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)" >"$TMP/p1" &
code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L/cohosts/2" >"$TMP/p2" &
wait
call GET "/live/$L"
expect "$(jv '.cohosts.map((c) => c.slot).join()')" 1 "SEC-2 Budi tidak kembali di cohosts"

echo '--- AC-CH25 19O serah + SEC-4 + AC-CH30'
call POST "/live/$L/cohosts" -H "$(bearer "$H")"
B4T=$(jv .token)
call POST "/live/$L/cohosts/pin" -H "$(bearer "$B4T")" -d "{\"pin\":\"$(jv .pin)\",\"app\":\"3.11.0\",\"active\":false}"
B4="$B4T.$(jv .session)"
expect "$(code -X POST -H "$(bearer "$H")" "$BASE/live/$L/handover" -d '{"slot":3}')" 400 "R16 slot 3"
call POST "/live/$L/handover" -H "$(bearer "$H")" -d '{"slot":1}'
expect "$STATUS" 202 "R16 serah ke slot 1"
call GET "/live/$L"
r=$(jv .rev)
oldkey=$(jv .hostKey)
expect "$(jv .handover)" '{"slot":1}' "amplop handover {slot: 1} tanpa until"
expect "$(code -X POST -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L/handover/claim" \
  -d "{\"tokenHash\":\"$(sha x | cut -c1-63)\"}")" 400 "SEC-4 tokenHash 63 hex"
expect "$(code -X POST -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L/handover/claim" \
  -d "{\"tokenHash\":\"$(sha x | tr a-f A-F)\"}")" 400 "SEC-4 tokenHash huruf besar"
expect "$(code -X POST -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L/handover/claim" \
  -d "{\"tokenHash\":\"$oldkey$(sha x | cut -c1-56)\"}")" 400 "SEC-4 prefiks = hostKey"
call GET "/live/$L"
expect "$(jv .handover),$(jv .hostKey)" "{\"slot\":1},$oldkey" "SEC-4 serah tetap tertunda, hostKey tetap"
call POST "/live/$L/handover/claim" -H "$(bearer "$B4")" -H "If-Match: \"$r\"" -d "{\"tokenHash\":\"$(sha x)\"}"
expect "$STATUS,$(jv .reason)" 410,expired "AC-CH30 Budi klaim serah untuk slot 1 → 410"
expect "$(code -X POST -H "$(bearer "$R")" "$BASE/live/$L/handover/claim" -d "{\"tokenHash\":\"$(sha x)\"}")" 428 \
  "AC-CH30 R17 tanpa If-Match"
call POST "/live/$L/handover/claim" -H "$(bearer "$R")" -H "If-Match: \"$((r - 1))\"" -d "{\"tokenHash\":\"$(sha x)\"}"
expect "$STATUS" 412 "AC-CH30 R17 rev basi"
N1=$(hex64)
N2=$(hex64)
code -X POST -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L/handover/claim" -d "{\"tokenHash\":\"$(sha "$N1")\"}" >"$TMP/p1" &
code -X POST -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L/handover/claim" -d "{\"tokenHash\":\"$(sha "$N2")\"}" >"$TMP/p2" &
wait
expect "$(pair)" 200403 "I-CH6 dua klaim paralel → satu 200 + satu 403 (slot sudah terhapus)"
call GET "/live/$L"
key=$(jv .hostKey)
if [ "$key" = "$(sha "$N1" | cut -c1-8)" ]; then NH=$N1; elif [ "$key" = "$(sha "$N2" | cut -c1-8)" ]; then NH=$N2; else fail "hostKey $key"; fi
expect "$(jv .rev),$(jv .handover),$(jv .handed),$(jv '.cohosts.map((c) => c.slot).join()')" "$r,null,1,2" \
  "AC-CH25 hostKey baru, rev tetap, handed 1, slot 1 hilang"
expect "$(code "$BASE/live/$L?since=$r")" 204 "AC-CH25 penonton tanpa 200 baru"
expect "$(code -X PUT -H "$(bearer "$B4")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)")" 200 "AC-CH25 Budi tetap menulis"
r=$((r + 1))
expect "$(code -X PUT -H "$(bearer "$H")" "$BASE/live/$L" -d "$(pl)")" 403 "AC-CH26 token lama R5"
expect "$(code -X PUT -H "$(bearer "$H")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)")" 403 "AC-CH26 token lama R6"
expect "$(code -X POST -H "$(bearer "$H")" "$BASE/live/$L/cohosts")" 403 "AC-CH26 token lama R9"
expect "$(code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L/cohosts/2")" 403 "AC-CH26 token lama R10"
expect "$(code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L/cohosts")" 403 "AC-CH26 token lama R11"
expect "$(code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L")" 403 "AC-CH26 token lama R12"
expect "$(code -X POST -H "$(bearer "$H")" "$BASE/live/$L/handover" -d '{"slot":2}')" 403 "AC-CH26 token lama R16"
call POST "/live/$L/cohosts" -H "$(bearer "$NH")"
expect "$STATUS,$(jv .slot)" 201,1 "AC-CH26 host baru undang → slot terkecil 1"
expect "$(code -X PUT -H "$(bearer "$R")" -H "If-Match: \"$r\"" "$BASE/live/$L" -d "$(pl)")" 403 "token Rina setelah serah → 403"

echo '--- R18 tolak + AC-CH28 kedaluwarsa'
expect "$(code -X POST -H "$(bearer "$B4")" "$BASE/live/$L/handover/decline" -d '{"reason":"active"}')" 410 "R18 tanpa serah → 410"
expect "$(code -X POST -H "$(bearer "$NH")" "$BASE/live/$L/handover" -d '{"slot":2}')" 202 "R16 host baru → slot 2"
expect "$(code -X POST -H "$(bearer "$B4")" "$BASE/live/$L/handover/decline" -d '{"reason":"active"}')" 204 "R18 active"
call GET "/live/$L"
expect "$(jv .handover),$(jv .declined),$(jv '.cohosts.find((c) => c.slot === 2).active')" \
  'null,{"slot":2,"reason":"active"},true' "R18 → declined, active"
call POST "/live/$L/handover" -H "$(bearer "$NH")" -d '{"slot":2}'
expect "$STATUS,$(jv .reason)" 409,active "R16 co-host active → 409"
call POST "/live/$L/handover" -H "$(bearer "$NH")" -d '{"slot":1}'
expect "$STATUS,$(jv .reason)" 409,notReady "R16 belum PIN → 409 notReady"
code -X POST -H "$(bearer "$B4")" "$BASE/live/$L/cohosts/hello" -d '{"app":"3.12.0","active":false}' >/dev/null
call POST "/live/$L/handover" -H "$(bearer "$NH")" -d '{"slot":2}'
expect "$STATUS,$(jv .reason)" 409,version "R16 versi beda → 409 version"
code -X POST -H "$(bearer "$B4")" "$BASE/live/$L/cohosts/hello" -d '{"app":"3.11.0","active":false}' >/dev/null
expect "$(code -X POST -H "$(bearer "$NH")" "$BASE/live/$L/handover" -d '{"slot":2}')" 202 "R16 → slot 2"
call GET "/live/$L"
r=$(jv .rev)
echo "     jeda 21 detik (serah 20 detik)…"
sleep 21
call POST "/live/$L/handover/claim" -H "$(bearer "$B4")" -H "If-Match: \"$r\"" -d "{\"tokenHash\":\"$(sha "$(hex64)")\"}"
expect "$STATUS,$(jv .reason)" 410,expired "AC-CH28 klaim setelah until → 410"
call GET "/live/$L"
expect "$(jv .handover),$(jv .hostKey)" "null,$(sha "$NH" | cut -c1-8)" "AC-CH28 host tetap"

echo '--- AC-CH9 19F takeover R5'
call GET "/live/$L"
m=$(jv .meta)
expect "$(code -X PUT -H "$(bearer "$NH")" "$BASE/live/$L" -d "$(pl)")" 204 "R5 host tanpa If-Match tetap 204"
call GET "/live/$L"
expect "$(jv '.cohosts.length'),$(jv .meta),$(jv .by)" "0,$((m + 1)),0" "AC-CH9 cohosts kosong, meta + 1"
call PUT "/live/$L" -H "$(bearer "$B4")" -H "If-Match: \"$(jv .rev)\"" -d "$(pl)"
expect "$STATUS,$(jv .reason)" 403,revoked "AC-CH9 Budi → revoked"
call POST "/live/$L/cohosts" -H "$(bearer "$NH")"
expect "$STATUS" 400 "R9 tanpa co-host + body kosong → 400"
call POST "/live/$L/cohosts" -H "$(bearer "$NH")" -d "$(pl)"
expect "$STATUS,$(jv .slot)" 201,1 "AC-CH2 R9 + payload saat 0 co-host"
expect "$(code -X DELETE -H "$(bearer "$NH")" "$BASE/live/$L/cohosts")" 200 "R11 cabut semua"
expect "$(code -X DELETE -H "$(bearer "$NH")" "$BASE/live/$L")" 204 "R12 host baru hapus"

echo '--- AC-CH20 19K PIN salah 5 kali'
call POST '/live?cohost=1' -d "$(pl)"
L=$(jv .code)
H=$(jv .token)
RT=$(jv .cohost.token)
RP=$(jv .cohost.pin)
pin() { call POST "/live/$L/cohosts/pin" -H "$(bearer "$1")" -d "{\"pin\":\"$2\",\"app\":\"3.11.0\",\"active\":false}"; }
pin "$RT" "$(wrong "$RP" 1)"
expect "$STATUS,$(jv .left)" 401,4 "AC-CH20 salah 1 → sisa 4"
pin "$RT" "$RP"
expect "$STATUS" 200 "AC-CH20 benar → sesi"
S1=$(jv .session)
pin "$RT" "$RP"
expect "$STATUS" 200 "AC-CH20 tab baru benar → sesi"
expect "$(code -X POST -H "$(bearer "$RT")" "$BASE/live/$L/cohosts/pin" -d '{"pin":"12","app":"3.11.0","active":false}')" 400 \
  "AC-CH20 PIN bukan 4 angka → 400 (tidak dihitung)"
pin "$RT" "$(wrong "$RP" 2)"
expect "$STATUS,$(jv .left)" 401,3 "AC-CH20 salah 2 → sisa 3 (fails tetap 1 setelah PIN benar)"
pin "$RT" "$(wrong "$RP" 3)"
expect "$STATUS,$(jv .left)" 401,2 "AC-CH20 salah 3 → sisa 2"
pin "$RT" "$(wrong "$RP" 4)"
expect "$STATUS,$(jv .left)" 401,1 "AC-CH20 salah 4 → sisa 1"
pin "$RT" "$(wrong "$RP" 5)"
expect "$STATUS,$(jv .reason)" 410,dead "AC-CH20 salah 5 → 410 dead"
pin "$RT" "$RP"
expect "$STATUS,$(jv .reason)" 410,dead "AC-CH20 PIN benar sesudah mati → 410"
call PUT "/live/$L" -H "$(bearer "$RT.$S1")" -H 'If-Match: "1"' -d "$(pl)"
expect "$STATUS,$(jv .reason)" 403,dead "AC-CH20 sesi lama → 403 dead"
call GET "/live/$L"
expect "$(jv '.cohosts[0].dead')" true "AC-CH20 amplop dead"
call POST "/live/$L/cohosts" -H "$(bearer "$H")"
expect "$STATUS,$(jv .slot)" 201,2 "AC-CH20 entri dead tetap mengisi slot 1"
BT=$(jv .token)
pin "$BT" "$(jv .pin)"
expect "$(code -X PUT -H "$(bearer "$BT.$(jv .session)")" -H 'If-Match: "1"' "$BASE/live/$L" -d "$(pl)")" 200 "AC-CH20 Budi tetap menulis"
expect "$(code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L/cohosts/1")" 200 "AC-CH20 cabut slot mati"
call POST "/live/$L/cohosts" -H "$(bearer "$H")"
expect "$STATUS,$(jv .slot)" 201,1 "AC-CH20 undang ulang → slot 1"
pin "$(jv .token)" "$(jv .pin)"
expect "$STATUS" 200 "AC-CH20 PIN baru → masuk"
pin "$RT" "$RP"
expect "$STATUS,$(jv .reason)" 403,revoked "AC-CH20/21 link lama + PIN → revoked"
expect "$(code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L")" 204 "hapus"

echo '--- I-CH7 / SEC-2: 6 R13 salah paralel, R6 ‖ R13 salah'
call POST '/live?cohost=1' -d "$(pl)"
L=$(jv .code)
H=$(jv .token)
RT=$(jv .cohost.token)
RP=$(jv .cohost.pin)
for i in 1 2 3 4 5 6; do
  curl -s -w ' %{http_code}\n' -X POST -H "$(bearer "$RT")" "$BASE/live/$L/cohosts/pin" \
    -d "{\"pin\":\"$(wrong "$RP" "$i")\",\"app\":\"3.11.0\",\"active\":false}" >"$TMP/q$i" &
done
wait
expect "$(cat "$TMP"/q? | sed -n 's/.*"left":\([0-9]\).* 401$/\1/p' | sort | tr -d '\n'),$(cat "$TMP"/q? | grep -c ' 410$')" \
  1234,2 "I-CH7 6 salah paralel → sisa 4,3,2,1 + dua 410 (tepat 5 dihitung)"
pin "$RT" "$RP"
expect "$STATUS" 410 "I-CH7 sesudahnya PIN benar → 410"
call POST "/live/$L/cohosts" -H "$(bearer "$H")"
BT=$(jv .token)
BP=$(jv .pin)
pin "$BT" "$(wrong "$BP" 1)"
expect "$(jv .left)" 4 "SEC-2 salah 1"
code -X PUT -H "$(bearer "$H")" -H 'If-Match: "1"' "$BASE/live/$L" -d "$(pl)" >"$TMP/p1" &
curl -s -X POST -H "$(bearer "$BT")" "$BASE/live/$L/cohosts/pin" \
  -d "{\"pin\":\"$(wrong "$BP" 2)\",\"app\":\"3.11.0\",\"active\":false}" >"$TMP/p2" &
wait
expect "$(cat "$TMP/p1"),$(cat "$TMP/p2")" '200,{"left":3}' "SEC-2 R6 ‖ R13 salah → keduanya tercatat"
pin "$BT" "$(wrong "$BP" 3)"
expect "$(jv .left)" 2 "SEC-2 fails tidak turun"
expect "$(code -X DELETE -H "$(bearer "$H")" "$BASE/live/$L")" 204 "hapus"
echo "SEMUA LOLOS"
