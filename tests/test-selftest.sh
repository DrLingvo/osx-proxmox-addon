#!/usr/bin/env bash
# End-to-end test of `osx-addon selftest` against a FAKE qm, so the real
# selftest flow (create -> ownership checks -> destroy) is verified offline,
# with no Proxmox and no real VM. Version: 0.1.2
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADDON_DIR="$(cd "$HERE/.." && pwd)"
STORE="$(mktemp -d)"
BIN="$(mktemp -d)"
trap 'rm -rf "$STORE" "$BIN"' EXIT

# Fake qm on PATH: backs VM existence and tags with files under $STORE.
cat > "$BIN/qm" <<'QM'
#!/usr/bin/env bash
STORE="$QM_STORE"
cmd="$1"; shift
case "$cmd" in
  status)  vmid="$1"; [ -f "$STORE/$vmid.exists" ] && { echo "status: stopped"; exit 0; } || exit 2 ;;
  create)  vmid="$1"; touch "$STORE/$vmid.exists"; : > "$STORE/$vmid.tags"; exit 0 ;;
  destroy) vmid="$1"; rm -f "$STORE/$vmid.exists" "$STORE/$vmid.tags"; exit 0 ;;
  config)  vmid="$1"; [ -s "$STORE/$vmid.tags" ] && echo "tags: $(cat "$STORE/$vmid.tags")"; echo "name: x"; exit 0 ;;
  set)     vmid="$1"; shift
           case "${1:-}" in
             --tags)   printf '%s' "${2:-}" > "$STORE/$vmid.tags" ;;
             --delete) : > "$STORE/$vmid.tags" ;;
           esac
           exit 0 ;;
  *) exit 0 ;;
esac
QM
chmod +x "$BIN/qm"

export QM_STORE="$STORE"
PATH="$BIN:$PATH" "$ADDON_DIR/osx-addon" selftest 99999
rc=$?
echo "--- selftest exit code: $rc ---"
[ "$rc" = 0 ]
