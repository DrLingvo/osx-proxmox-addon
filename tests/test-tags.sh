#!/usr/bin/env bash
# Offline tests for lib/ht-tags.sh — runs anywhere, no Proxmox needed.
# Version: 0.1.0
# A fake `qm` backed by a temp file stands in for the real one.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TAGFILE="$(mktemp)"
trap 'rm -f "$TAGFILE"' EXIT

# Fake qm: supports `qm config <id>` and `qm set <id> --tags <v>` / `--delete tags`.
qm() {
    case "$1" in
        config) [ -s "$TAGFILE" ] && echo "tags: $(cat "$TAGFILE")"; echo "name: test";;
        set)    shift 2
                if [ "${1:-}" = "--delete" ]; then : > "$TAGFILE";
                else shift; printf '%s' "${1:-}" > "$TAGFILE"; fi;;
    esac
    return 0
}
export -f qm
. "$HERE/../lib/ht-tags.sh"

pass=0; fail=0
ok()  { if eval "$2"; then echo "ok  - $1"; pass=$((pass+1)); else echo "FAIL- $1"; fail=$((fail+1)); fi; }

: > "$TAGFILE"
ok "unclaimed has empty identity"        '[ -z "$(ht_identity_of 1)" ]'
ht_add_tag 1 ht-osx
ok "after claim osx, identity=osx"       '[ "$(ht_identity_of 1)" = osx ]'
ht_add_tag 1 ht-vgpu
ok "modifier stacks (ht-vgpu present)"   'ht_has_tag 1 ht-vgpu'
ok "identity still osx with modifier"    '[ "$(ht_identity_of 1)" = osx ]'
ht_add_tag 1 ht-osx
ok "claim is idempotent (no dup tag)"    '[ "$(ht_get_tags 1 | grep -cx ht-osx)" = 1 ]'
printf 'prod;ht-osx;ht-vgpu' > "$TAGFILE"
ok "foreign tag preserved on read"       'ht_has_tag 1 prod'
ht_remove_tag 1 ht-osx
ok "remove identity keeps foreign+modifier" 'ht_has_tag 1 prod && ht_has_tag 1 ht-vgpu && ! ht_has_tag 1 ht-osx'

echo "--- $pass passed, $fail failed ---"
[ "$fail" = 0 ]
