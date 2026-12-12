#!/usr/bin/env bash
# install.sh — embed upstream osx-proxmox-next (pinned) WITHOUT running any of
# its host-level fixes (no kernel cmdline edits, no ignore_msrs, no gpu-setup).
# Version: 0.1.0
#
# This only prepares the upstream CLI so `osx-addon` can call it. It makes no
# VM changes and touches no host GPU/KVM state.

set -euo pipefail

# ============================================================================
# CONFIG BLOCK
# ============================================================================
INSTALL_VERSION="0.1.0"
UPSTREAM_REPO="${UPSTREAM_REPO:-https://github.com/lucid-fabrics/osx-proxmox-next}"
UPSTREAM_REF="${UPSTREAM_REF:-main}"       # pin to a tag/commit for reproducibility
UPSTREAM_DIR="${UPSTREAM_DIR:-/opt/osx-proxmox-next}"
# ============================================================================

printf '=== osx-addon install.sh v%s ===\n' "$INSTALL_VERSION" >&2
[ "$(id -u)" = 0 ] || { echo "run as root on the Proxmox host" >&2; exit 1; }

if [ -d "$UPSTREAM_DIR/.git" ]; then
    echo "updating upstream in $UPSTREAM_DIR (ref: $UPSTREAM_REF)" >&2
    git -C "$UPSTREAM_DIR" fetch --depth 1 origin "$UPSTREAM_REF"
    git -C "$UPSTREAM_DIR" checkout -q FETCH_HEAD
else
    echo "cloning upstream into $UPSTREAM_DIR (ref: $UPSTREAM_REF)" >&2
    git clone --depth 1 --branch "$UPSTREAM_REF" "$UPSTREAM_REPO" "$UPSTREAM_DIR" 2>/dev/null \
        || git clone "$UPSTREAM_REPO" "$UPSTREAM_DIR"
fi

# Build only the upstream Python CLI in its own venv. We deliberately do NOT run
# upstream's interactive installer / host-check, so no host fix can be applied.
if [ ! -x "$UPSTREAM_DIR/.venv/bin/python" ]; then
    python3 -m venv "$UPSTREAM_DIR/.venv"
fi
"$UPSTREAM_DIR/.venv/bin/pip" install -q --upgrade pip
if [ -f "$UPSTREAM_DIR/pyproject.toml" ] || [ -f "$UPSTREAM_DIR/setup.py" ]; then
    "$UPSTREAM_DIR/.venv/bin/pip" install -q "$UPSTREAM_DIR"
elif [ -f "$UPSTREAM_DIR/requirements.txt" ]; then
    "$UPSTREAM_DIR/.venv/bin/pip" install -q -r "$UPSTREAM_DIR/requirements.txt"
fi

echo "done. upstream CLI expected at: $UPSTREAM_DIR/.venv/bin/osx-next-cli" >&2
echo "next: ./osx-addon preflight" >&2
