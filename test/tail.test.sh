#!/usr/bin/env bash
# A pile that holds a git repository never needs a squash. Seal the history as it grows: a base (a
# bundle with no prerequisites), then each amendment as an incremental bundle. When holders should
# stop carrying the old checkpoints, APPEND a new base. The latest material is the tail from the
# newest base: reveal that tail, and a holder of only the tail verifies it against the signed chain,
# rebuilds the repository exactly, and never needs a sealed block. Then the contrast: the same blocks
# squashed (re-chained) break every seq-keyed thing, and nothing flags it.
# Needs age, openssl, jq and git; the signature legs run where ssh-keygen exists.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"; cd "$root"
. bin/lib.sh
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "  ok: $*"; }
says() { set +e; local o; o="$("$@" 2>&1)"; set -e; printf '%s' "$o"; }
refuses() { set +e; "$@" >/dev/null 2>&1; local st=$?; set -e; [ "$st" != "0" ]; }
for t in age git; do command -v "$t" >/dev/null 2>&1 || { echo "  skip: $t absent"; exit 0; }; done
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

age-keygen -o "$work/id" 2>/dev/null; recip="$(age-keygen -y "$work/id")"
signkey=""; vfy() { DP_ALLOW_UNSIGNED=1 bin/verify --source drop "$@"; }
if command -v ssh-keygen >/dev/null 2>&1; then
  ssh-keygen -q -t ed25519 -N '' -f "$work/key"; signkey="$work/key"
  printf 'drop %s\n' "$(cut -d' ' -f1,2 "$work/key.pub")" > "$work/drop.signers"
  vfy() { bin/verify --source drop --signers "$work/drop.signers" "$@"; }
fi
p="$work/pile"; m="$p/inbox/manifest.json"
pack() {
  local s=(); [ -n "$signkey" ] && s=(--sign "$signkey")
  bin/drop-pack --dir "$p" --recipient "$recip" "${s[@]}" --name-by-hash "$1" >/dev/null 2>&1 || fail "drop-pack refused $1"
}
block() { jq -r ".entries[$2].block" "$1"; }

# The repository whose bytes the pile holds.
src="$work/src"; git init -q -b main "$src"
g() { git -C "$src" -c user.name=t -c user.email=t@example.org "$@"; }
amend() { printf '%s\n' "$2" >> "$src/$1"; g add -A; g commit -qm "$3"; g rev-parse main; }
bundle() { git -C "$src" bundle create "$@" >/dev/null 2>&1 || fail "git bundle create $*"; }
fresh() { rm -rf "$1"; git init -q --bare "$1"; }

echo "[1] a repository sealed as it grows: a base, then each amendment as an incremental bundle"
head -c 24000 /dev/urandom | base64 > "$src/field-notes.txt"
t0="$(amend notes.md 'the first page' 'one')"
bundle "$work/b0" main;            pack "$work/b0"
t1="$(amend notes.md 'a second page' 'two')"
bundle "$work/b1" main "^$t0";     pack "$work/b1"
t2="$(amend other.md 'a page elsewhere' 'three')"
bundle "$work/b2" main "^$t1";     pack "$work/b2"
cp "$m" "$work/held-early.json"
vfy --dir "$p" >/dev/null 2>&1 || fail "the chain of three does not verify"
ok "a base and two amendments, three blocks, each under its own key; an early reader keeps this manifest"

echo "[2] an amendment alone rebuilds nothing: a tail has to start at a base"
DP_IDENTITY_FILE="$work/id" bin/decrypt --dir "$p" --source drop --seq 2 > "$work/open2" 2>/dev/null || fail "decrypt seq 2"
fresh "$work/empty"
refuses git -C "$work/empty" bundle verify "$work/open2" || fail "an incremental bundle verified with nothing under it"
case "$(says git -C "$work/empty" bundle verify "$work/open2")" in *prerequisite*) ;; *) fail "the refusal did not name the prerequisite";; esac
ok "git refuses it for the prerequisite it lacks"

echo "[3] a new base is APPENDED, never written over the old: the chain only grows"
bundle "$work/b3" main;            pack "$work/b3"      # a fresh full base at the current tip
t4="$(amend notes.md 'a third page' 'four')"
bundle "$work/b4" main "^$t2";     pack "$work/b4"
[ "$(jq -cS '.entries[0:3]' "$m")" = "$(jq -cS '.entries' "$work/held-early.json")" ] || fail "an earlier entry changed"
vfy --dir "$p" --extends "$work/held-early.json" >/dev/null 2>"$work/log" || { cat "$work/log"; fail "--extends refused a chain that only grew"; }
grep -q 'extends the head held earlier' "$work/log" || fail "--extends did not say what it checked"
ok "5 blocks; the head held earlier is a prefix of this one (bin/verify --extends)"

echo "[4] reveal the tail from the newest base, and nothing before it"
proof="$(DP_IDENTITY_FILE="$work/id" bin/prove --dir "$p" --source drop --from 3 2>/dev/null | tail -1)"
[ "$(jq -c '.block_keys | keys | map(tonumber) | sort' "$proof")" = "[3,4]" ] || fail "the tail bundle is not exactly seq 3-4"
bin/revealed --dir "$p" --never 0-2 >/dev/null 2>&1 || fail "the ledger cannot vouch that 0-2 stayed sealed"
refuses bin/revealed --dir "$p" --never 3 || fail "the ledger does not know the tail went out"
ok "keys for seq 3-4 only, recorded in the ledger; 0-2 provably never disclosed"

echo "[5] a holder of only the tail: the smaller claim, the proof, and the repository exactly"
h="$work/holder"; mkdir -p "$h/inbox"; cp "$m" "$h/inbox/"
for s in 3 4; do cp "$p/inbox/$(block "$m" $s)" "$h/inbox/"; done
[ "$(vfy --dir "$h" --partial 2>/dev/null)" = "verified-partial 2/5" ] || fail "the tail holder's partial claim is wrong"
[ "$(bin/prove --dir "$h" --check "$proof" 2>/dev/null)" = "proven" ] || fail "the tail does not prove against the signed chain"
fresh "$work/rebuilt"
for s in 3 4; do
  dp_dec "$(jq -r ".block_keys[\"$s\"]" "$proof")" "$h/inbox/$(block "$m" $s)" "$work/t$s"
  git -C "$work/rebuilt" fetch -q "$work/t$s" main:main 2>/dev/null || fail "seq $s does not apply"
done
[ "$(git -C "$work/rebuilt" rev-parse main)" = "$t4" ] || fail "the rebuilt head is not the repository's"
[ "$(git -C "$work/rebuilt" rev-parse main^{tree})" = "$(g rev-parse main^{tree})" ] || fail "the rebuilt tree differs"
tailb=0; allb=0
for s in 0 1 2 3 4; do b="$(wc -c < "$p/inbox/$(block "$m" $s)")"; allb=$((allb+b)); [ "$s" -ge 3 ] && tailb=$((tailb+b)); done
ok "verified-partial 2/5, proven, and the same commit $(printf '%.12s' "$t4"); carried $tailb of $allb sealed bytes"

echo "[6] the tail changes: one more amendment, appended and revealed on its own"
cp "$m" "$h/held-at-reveal.json"
t5="$(amend notes.md 'a fourth page' 'five')"
bundle "$work/b5" main "^$t4";     pack "$work/b5"
cp "$m" "$h/inbox/manifest.json"; cp "$p/inbox/$(block "$m" 5)" "$h/inbox/"
vfy --dir "$h" --partial --extends "$h/held-at-reveal.json" >/dev/null 2>&1 || fail "the holder cannot see the pile only grew"
[ "$(bin/prove --dir "$h" --check "$proof" 2>/dev/null)" = "proven" ] || fail "the earlier proof stopped proving after the pile grew"
more="$(DP_IDENTITY_FILE="$work/id" bin/prove --dir "$p" --source drop --seqs 5 2>/dev/null | tail -1)"
[ "$(bin/prove --dir "$h" --check "$more" 2>/dev/null)" = "proven" ] || fail "the new tail block does not prove"
dp_dec "$(jq -r '.block_keys["5"]' "$more")" "$h/inbox/$(block "$m" 5)" "$work/t5"
git -C "$work/rebuilt" fetch -q "$work/t5" main:main 2>/dev/null || fail "seq 5 does not apply on the rebuilt tail"
[ "$(git -C "$work/rebuilt" rev-parse main)" = "$t5" ] || fail "the holder is not at the new head"
bin/revealed --dir "$p" --never 0-2 >/dev/null 2>&1 || fail "the older blocks were disclosed along the way"
ok "the earlier proof still proves; the holder moves to $(printf '%.12s' "$t5") with one more block; 0-2 still sealed"
bin/revealed --dir "$p" --withhold 0-2 --reason "the checkpoints before the newest base stay sealed" >/dev/null 2>&1 \
  || fail "could not mark 0-2 withheld"
case "$(says env DP_IDENTITY_FILE="$work/id" bin/prove --dir "$p" --source drop --from 2)" in
  *WITHHELD*) ;; *) fail "a tail reaching back into withheld blocks was not refused";; esac
ok "a tail that reaches back into withheld blocks is refused, as an interior set is"

echo "[7] the squash, for contrast: the same blocks re-chained from the newest base"
q="$work/squashed"; mkdir -p "$q/inbox" "$q/reports"
jq '.entries[3:] as $e | [range(0; $e | length) as $i | $e[$i] + {seq: $i, prev_hash: (if $i == 0 then null else $e[$i - 1].this_hash end)}]' \
  "$m" > "$work/sq-entries"
dg="$(jq -cS '.' "$work/sq-entries" | tr -d '\n' | sha256sum | cut -d' ' -f1)"; sig=null
if [ -n "$signkey" ]; then
  sig="$(printf '%s' "$dg" | ssh-keygen -Y sign -n data-pile-drop -f "$signkey" 2>/dev/null | base64 -w0 | jq -R .)"
fi
jq -n --slurpfile e "$work/sq-entries" --arg dg "$dg" --argjson sig "$sig" \
  '{version: 1, source: "drop", entries: $e[0], head: {seq: ($e[0] | length - 1), digest: $dg, sig: $sig}}' > "$q/inbox/manifest.json"
for s in 3 4 5; do cp "$p/inbox/$(block "$m" $s)" "$p/inbox/$(jq -r ".entries[$s].key" "$m")" "$q/inbox/"; done
cp "$p/reports/revealed.json" "$q/reports/"
[ "$(vfy --dir "$q" 2>/dev/null)" = "verified" ] || fail "the squashed chain should verify on its own"
ok "it verifies on its own, byte-identical blocks under new seqs: nothing flags it"
case "$(says vfy --dir "$q" --extends "$h/held-at-reveal.json")" in
  *"does NOT extend"*) ;; *) fail "an earlier holder was not told the chain was rewritten";; esac
case "$(says vfy --dir "$q" --extends "$work/held-early.json")" in
  *"were rewritten"*) ;; *) fail "a holder of an equally long chain was not told its entries were rewritten";; esac
ok "every earlier holder is refused: cut from five entries, or three entries rewritten"
refuses bin/prove --dir "$q" --check "$proof" || fail "a proof published by seq survived renumbering"
ok "the published tail proof no longer checks: its keys are filed under seqs that moved"
bin/revealed --dir "$q" --never 0 >/dev/null 2>&1 || fail "expected the ledger to (wrongly) vouch for seq 0"
dp_dec "$(jq -r '.block_keys["3"]' "$proof")" "$q/inbox/$(block "$q/inbox/manifest.json" 0)" "$work/q0"
cmp -s "$work/q0" "$work/t3" || fail "expected the published key to open the squashed seq 0"
[ "$(jq -r '.withheld[0].seqs' "$q/reports/revealed.json")" = "0-2" ] || fail "expected the withhold mark to have come along"
ok "the ledger now vouches 'never disclosed' for seq 0 and marks 0-2 withheld, while a published key opens seq 0"
[ "$(cd "$q/inbox" && ls *.enc | sort)" = "$(for s in 3 4 5; do block "$m" $s; done | sort)" ] || fail "the squash changed a block"
ok "and it shed nothing a tail holder carried: the same three blocks"
echo "PASS: a repository in a pile: append the base, reveal the tail, never squash"
