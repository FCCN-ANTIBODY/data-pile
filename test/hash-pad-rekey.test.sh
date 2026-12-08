#!/usr/bin/env bash
# drop-pack --name-by-hash --pad, and bin/rekey: the three things a journal needs to keep its own text
# in a drop feed (one source per piece, small chunks, a key pair that can change hands). Needs age,
# openssl, jq; the signature legs run where ssh-keygen exists and are skipped (and say so) where not.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"; cd "$root"
. bin/lib.sh
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "  ok: $*"; }
command -v age >/dev/null 2>&1 || { echo "  skip: age absent"; exit 0; }
signed=0; command -v ssh-keygen >/dev/null 2>&1 && signed=1

age-keygen -o "$work/old.id" 2>/dev/null; old="$(age-keygen -y "$work/old.id")"
age-keygen -o "$work/new.id" 2>/dev/null; new="$(age-keygen -y "$work/new.id")"
sign=(); vfy() { DP_ALLOW_UNSIGNED=1 bin/verify --dir "$work/p" --source drop >/dev/null 2>&1; }
if [ "$signed" = 1 ]; then
  ssh-keygen -q -t ed25519 -N '' -f "$work/old.key"; ssh-keygen -q -t ed25519 -N '' -f "$work/new.key"
  printf 'drop %s\n' "$(cut -d' ' -f1,2 "$work/old.key.pub")" > "$work/old.signers"
  printf 'drop %s\n' "$(cut -d' ' -f1,2 "$work/new.key.pub")" > "$work/new.signers"
  sign=(--sign "$work/old.key")
  vfy() { bin/verify --dir "$work/p" --source drop --signers "$1" >/dev/null 2>&1; }
fi

echo "[1] --name-by-hash --pad 32: blocks named by their own hash, every one a multiple of 32"
printf 'A heading' > "$work/a"; printf 'A paragraph of a piece, long enough to need two pad quanta.\n\n' > "$work/b"; : > "$work/c"
bin/drop-pack --dir "$work/p" --recipient "$old" "${sign[@]}" --name-by-hash --pad 32 "$work/a" "$work/b" "$work/c" >/dev/null 2>&1 \
  || fail "drop-pack refused"
m="$work/p/inbox/manifest.json"
for i in 0 1 2; do
  b="$(jq -r ".entries[$i].block" "$m")"; h="$(jq -r ".entries[$i].this_hash" "$m")"
  [ "sha256:${b%.enc}" = "$h" ] || fail "seq $i is named $b, not by its hash $h"
  [ "$(jq -r ".entries[$i].key" "$m")" = "${b%.enc}.kage" ] || fail "seq $i key is not named after its block"
  [ $(( $(wc -c < "$work/p/inbox/$b") % 32 )) = 0 ] || fail "seq $i is not padded to 32"
  [ "$(jq -r ".entries[$i].pad" "$m")" = 32 ] || fail "seq $i does not record pad: 32"
done
[ "$(wc -c < "$work/p/inbox/$(jq -r '.entries[0].block' "$m")")" = 32 ] || fail "a 9-byte heading should seal to exactly 32 bytes"
ok "3 blocks, hash-named, padded, pad recorded on each entry"
vfy "$work/old.signers" || fail "bin/verify rejected a hash-named, padded chain"
ok "bin/verify accepts it$( [ "$signed" = 1 ] && echo ', signature included' || echo ' (unsigned: no ssh-keygen)')"

echo "[2] bin/decrypt hands back what was sealed, not the padding"
for i in 0 1 2; do
  DP_IDENTITY_FILE="$work/old.id" bin/decrypt --dir "$work/p" --source drop --seq "$i" > "$work/out" 2>/dev/null || fail "decrypt seq $i"
  cmp -s "$work/out" "$work/$(printf 'abc' | cut -c$((i+1)))" || fail "seq $i decrypts to something other than what was sealed"
done
ok "a, b and the empty artifact round-trip byte for byte"
if command -v node >/dev/null 2>&1; then
  node --input-type=module -e '
    import { readFileSync } from "node:fs";
    const { openFeed, openDisclosed } = await import(process.argv[1] + "/bin/feed-open.mjs");
    const dir = process.argv[2] + "/p/inbox/", m = JSON.parse(readFileSync(dir + "manifest.json"));
    const blocks = {}, keyFiles = {};
    for (const e of m.entries) { blocks[e.block] = new Uint8Array(readFileSync(dir + e.block)); keyFiles[e.key] = new Uint8Array(readFileSync(dir + e.key)); }
    const identity = readFileSync(process.argv[2] + "/old.id", "utf8").split("\n").find((l) => l.startsWith("AGE-SECRET-KEY-"));
    const { records } = await openFeed({ manifest: m, blocks, keyFiles, identity });
    if (records[0].text !== "A heading" || records[2].bytes.length !== 0) throw new Error("openFeed did not unpad");
  ' "$root" "$work" || fail "feed-open openFeed disagrees with bash on pad/v1"
  ok "feed-open.mjs unpads the same way"
fi

echo "[3] bin/rekey: new recipient, new signer, not one block or hash changed"
before="$(jq -cS '.entries' "$m" | sha256sum)"; blocks_before="$(cd "$work/p/inbox" && sha256sum *.enc)"
rk=(); [ "$signed" = 1 ] && rk=(--sign "$work/new.key")
DP_IDENTITY_FILE="$work/old.id" bin/rekey --dir "$work/p" --recipient "$new" "${rk[@]}" >/dev/null 2>&1 || fail "rekey refused"
[ "$(jq -cS '.entries' "$m" | sha256sum)" = "$before" ] || fail "rekey changed the entries"
[ "$(cd "$work/p/inbox" && sha256sum *.enc)" = "$blocks_before" ] || fail "rekey changed a block"
ok "entries and every block byte-identical"
DP_IDENTITY_FILE="$work/new.id" bin/decrypt --dir "$work/p" --source drop --seq 1 > "$work/out" 2>/dev/null && cmp -s "$work/out" "$work/b" \
  || fail "the new identity cannot open what was re-wrapped to it"
! DP_IDENTITY_FILE="$work/old.id" bin/decrypt --dir "$work/p" --source drop --seq 1 >/dev/null 2>&1 || fail "the OLD identity still opens a re-wrapped key"
ok "the new identity opens every key, the old one no longer does"
if [ "$signed" = 1 ]; then
  vfy "$work/new.signers" || fail "the re-signed head does not verify under the new signer"
  ! vfy "$work/old.signers" || fail "the head still verifies under the OLD signer"
  ok "the head verifies under the new signer and not the old"
fi
printf 'a key file that opens to the wrong key' > "$work/bad"; age -r "$new" -o "$work/p/inbox/$(jq -r '.entries[0].key' "$m")" "$work/bad"
! DP_IDENTITY_FILE="$work/new.id" bin/rekey --dir "$work/p" --recipient "$old" >/dev/null 2>&1 || fail "rekey carried forward a key that misses its commitment"
ok "a key that misses its commitment is refused, not re-wrapped"
echo "hash, pad and rekey: all passed"
