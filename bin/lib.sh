#!/usr/bin/env bash
# Shared helpers for the data-pile toolbox. Source this; don't run it.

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

# Length padding (pad/v1), for blocks small enough that their exact size would say something.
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

# Collapse a space-separated ascending seq list into " 3-9,14,20-21".
dp_ranges() { # "3 4 5 7"
  printf '%s' "$1" | tr ' ' '\n' | awk '
    NF { if (s == "") { s = e = $1 }
         else if ($1 == e + 1) { e = $1 }
         else { out = out sep (s == e ? s : s "-" e); sep = ","; s = e = $1 } }
    END { if (s != "") out = out sep (s == e ? s : s "-" e); if (out != "") print " " out }'
}

# Expand "0,30-36,41" into ascending unique seqs, one per line — the inverse of dp_ranges.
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

# Rewrite a line in place, portably.
dp_set_line() {
  local file="$1" prefix="$2" repl="$3" mode="${4:-all}" tmp
  tmp="$(mktemp)" || return 1
  awk -v p="$prefix" -v r="$repl" -v m="$mode" '
    index($0, p) == 1 && (m != "first" || !done) { print r; if (m == "first") done = 1; next }
    { print }
  ' "$file" > "$tmp" && mv "$tmp" "$file"
}

# Where the PILE lives — which stops being where the ENGINE lives the moment this repo is mounted.
dp_site() { # ENGINE_ROOT
  if [ -n "${DP_SITE:-}" ]; then printf '%s' "$DP_SITE"; return 0; fi
  case "$(basename "$1")" in
    .pile-engine) (cd "$1/.." && pwd);;
    *)            printf '%s' "$1";;
  esac
}

# Set operations on seq lists. NOT `comm`: comm requires LEXICAL order, while everything here produces NUMERIC order.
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
