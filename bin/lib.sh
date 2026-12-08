#!/usr/bin/env bash
# Shared helpers for the data-pile toolbox. Source this; don't run it.
#
# Crypto primitives (kept deliberately small, near-zero deps: age, openssl, jq, sha256sum):
#   ratchet:   K_{n+1} = sha256("ratchet:" || K_n)        one-way; forward-only disclosure
#   commit:    ratchet_pub = sha256("pub:" || K_n)        published-safe commitment to K_n
#   block iv:  iv = sha256("iv:" || K_n)[:16]             unique per block (each block has its own key)
#   block enc: aes-256-ctr under K_n                      integrity comes from the signed manifest
#
# All keys are 64-hex-char (32-byte) strings.

set -euo pipefail

dp_sha256_str() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }
dp_sha256_file() { sha256sum "$1" | cut -d' ' -f1; }

dp_ratchet_next() { dp_sha256_str "ratchet:$1"; }
dp_ratchet_pub()  { dp_sha256_str "pub:$1"; }
dp_iv()           { dp_sha256_str "iv:$1" | cut -c1-32; }

dp_enc() { # KHEX IN OUT
  openssl enc -aes-256-ctr -K "$1" -iv "$(dp_iv "$1")" -in "$2" -out "$3"
}
dp_dec() { # KHEX IN OUT  (OUT="-" for stdout)
  if [ "$3" = "-" ]; then
    openssl enc -d -aes-256-ctr -K "$1" -iv "$(dp_iv "$1")" -in "$2"
  else
    openssl enc -d -aes-256-ctr -K "$1" -iv "$(dp_iv "$1")" -in "$2" -out "$3"
  fi
}

# Length padding (pad/v1), for blocks small enough that their exact size would say something: a
# 4-byte big-endian true length, the bytes, then zeros up to a multiple of Q. AES-CTR keeps lengths
# exactly, so without this a withheld one-line chunk discloses its length to the byte. An entry that
# was padded carries `pad: Q`, and whoever decrypts it unpads.
dp_pad() { # Q IN OUT
  local q="$1" n total z
  n="$(wc -c < "$2" | tr -d ' ')"
  total=$(( ((4 + n + q - 1) / q) * q )); z=$(( total - 4 - n ))
  { printf "$(printf '\\%03o\\%03o\\%03o\\%03o' $(( (n>>24)&255 )) $(( (n>>16)&255 )) $(( (n>>8)&255 )) $(( n&255 )))"
    cat "$2"; head -c "$z" /dev/zero; } > "$3"
}
dp_unpad() { # stdin -> stdout
  local tmp n; tmp="$(mktemp)"; cat > "$tmp"
  n=$(( 16#$(head -c 4 "$tmp" | od -An -tx1 | tr -d ' \n') ))
  [ "$n" -le "$(( $(wc -c < "$tmp") - 4 ))" ] || { rm -f "$tmp"; dp_die "pad/v1: length prefix exceeds the block"; }
  head -c "$(( 4 + n ))" "$tmp" | tail -c +5; rm -f "$tmp"   # head of a FILE: no early close, no SIGPIPE under pipefail
}

# Canonical serialization of the manifest entries array -> the digest the head signs.
dp_entries_digest() { # MANIFEST_FILE
  jq -cS '.entries' "$1" | tr -d '\n' | sha256sum | cut -d' ' -f1
}

# Collapse a space-separated ascending seq list into " 3-9,14,20-21" — so a partial
# verification can name every unchecked entry without printing 100k numbers.
dp_ranges() { # "3 4 5 7"
  printf '%s' "$1" | tr ' ' '\n' | awk '
    NF { if (s == "") { s = e = $1 }
         else if ($1 == e + 1) { e = $1 }
         else { out = out sep (s == e ? s : s "-" e); sep = ","; s = e = $1 } }
    END { if (s != "") out = out sep (s == e ? s : s "-" e); if (out != "") print " " out }'
}

# Expand "0,30-36,41" into ascending unique seqs, one per line — the inverse of dp_ranges.
# Refuses malformed input rather than silently dropping it: a disclosure spec is the one place
# a typo must not quietly reveal (or withhold) the wrong block.
dp_expand_seqs() { # SPEC
  printf '%s' "$1" | tr ',' '\n' | awk '
    function bad(m) { print "data-pile: bad --seqs spec: " m > "/dev/stderr"; exit 1 }
    NF == 0 { next }
    {
      if ($0 ~ /^[0-9]+$/) { print $0 + 0 }
      else if ($0 ~ /^[0-9]+-[0-9]+$/) {
        split($0, r, "-")
        if (r[2] + 0 < r[1] + 0) bad("descending range \"" $0 "\"")
        for (i = r[1] + 0; i <= r[2] + 0; i++) print i
      }
      else bad("\"" $0 "\" is not N or N-M")
    }' | sort -n -u
}

# Rewrite a line in place, portably. NOT `sed -i`: GNU and BSD disagree on it (BSD reads the
# NEXT ARGUMENT as a backup suffix, so `sed -i "s|...|" f` silently treats the script as the
# suffix and the filename as the script) and on the `0,/re/` address, which is a GNU extension.
# On macOS that combination left pile.yml UNEDITED — a mis-provisioned pile that looked like a
# provisioned one. The offline origin runs on the operator's own machine, so "works on the CI
# runner" is not the bar.
#
#   dp_set_line FILE PREFIX REPLACEMENT [first]
#
# PREFIX is a LITERAL line prefix, not a regex — nothing here needs matching power, and literal
# prefixes cannot be broken by a value containing regex or delimiter characters.
dp_set_line() {
  local file="$1" prefix="$2" repl="$3" mode="${4:-all}" tmp
  tmp="$(mktemp)" || return 1
  awk -v p="$prefix" -v r="$repl" -v m="$mode" '
    index($0, p) == 1 && (m != "first" || !done) { print r; if (m == "first") done = 1; next }
    { print }
  ' "$file" > "$tmp" && mv "$tmp" "$file"
}

# Where the PILE lives — which stops being where the ENGINE lives the moment this repo is
# mounted. Standing alone, this checkout IS the pile (the template posture, unchanged). Mounted
# at `.pile-engine/` inside a journal or a node, the pile is the mounting site one level up, and
# the engine holds only machinery.
#
# Detected by the mount NAME, matching how every other engine in the constellation is mounted
# (.journal-engine, .tell-engine, .atlas-engine, .antidote-engine) — not by hunting for a
# pile.yml, which would find the engine's own template file and silently operate on the wrong
# repo. DP_SITE overrides both, for a layout nobody has thought of yet.
dp_site() { # ENGINE_ROOT
  if [ -n "${DP_SITE:-}" ]; then printf '%s' "$DP_SITE"; return 0; fi
  case "$(basename "$1")" in
    .pile-engine) (cd "$1/.." && pwd);;
    *)            printf '%s' "$1";;
  esac
}

# Set operations on seq lists. NOT `comm`: comm requires LEXICAL order, while everything here
# produces NUMERIC order (`seq`, `sort -n`), and past 9 those disagree — 10 sorts before 2. BSD
# comm tolerates the mismatch silently and GNU comm refuses, so a comm-based version passes on a
# mac and fails in CI, which is the worst way to learn it. awk needs no ordering at all.
dp_set_minus() { # "A LIST" "B LIST"  -> members of A not in B, in A's order
  awk 'NR==FNR { b[$1]; next } !($1 in b)' <(printf '%s\n' $2) <(printf '%s\n' $1) | tr '\n' ' '
}
dp_set_and() {   # "A LIST" "B LIST"  -> members of A also in B, in A's order
  awk 'NR==FNR { b[$1]; next } ($1 in b)'  <(printf '%s\n' $2) <(printf '%s\n' $1) | tr '\n' ' '
}

dp_die() { echo "data-pile: $*" >&2; exit 1; }
dp_log() { echo "data-pile: $*" >&2; }

# Resolve the feed branch for a source from pile.yml (no YAML dep: grep the simple shape).
dp_source_branch() { # SOURCE_NAME PILE_YML
  awk -v s="$1" '
    $1=="-" && $2=="name:" { cur=$3 }
    cur==s && $1=="branch:" { print $2; exit }
  ' "$2"
}
dp_source_signer() { # SOURCE_NAME PILE_YML
  awk -v s="$1" '
    $1=="-" && $2=="name:" { cur=$3 }
    cur==s && $1=="signer:" { gsub(/"/,"",$2); print $2; exit }
  ' "$2"
}
# The Tell gateway base URL this pile PULLS the source's encrypted feed from.
dp_source_url() { # SOURCE_NAME PILE_YML
  awk -v s="$1" '
    $1=="-" && $2=="name:" { cur=$3 }
    cur==s && $1=="url:" { gsub(/"/,"",$2); print $2; exit }
  ' "$2"
}
