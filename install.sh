#!/usr/bin/env bash
# install.sh — embed upstream osx-proxmox-next (pinned) WITHOUT running any of
# its host-level fixes (no kernel cmdline edits, no ignore_msrs, no gpu-setup).
# Version: 0.1.1
#
# Fetches upstream via a release/source tarball (curl), so the Proxmox host does
# NOT need git. Makes no VM changes and touches no host GPU/KVM state.

set -euo pipefail

# ============================================================================
# CONFIG BLOCK
# ============================================================================
INSTALL_VERSION="0.1.1"
UPSTREAM_REPO="${UPSTREAM_REPO:-https://github.com/lucid-fabrics/osx-proxmox-next}"
UPSTREAM_REF="${UPSTREAM_REF:-main}"       # pin to a tag/commit for reproducibility
UPSTREAM_DIR="${UPSTREAM_DIR:-/opt/osx-proxmox-next}"
# ============================================================================

printf '=== osx-addon install.sh v%s ===\n' "$INSTALL_VERSION" >&2
[ "$(id -u)" = 0 ] || { echo "run as root on the Proxmox host" >&2; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "curl is required" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "fetching upstream tarball ($UPSTREAM_REF) — no git needed" >&2
curl -fsSL -o "$tmp/src.tar.gz" "$UPSTREAM_REPO/archive/$UPSTREAM_REF.tar.gz"
rm -rf "$UPSTREAM_DIR"
mkdir -p "$UPSTREAM_DIR"
tar xzf "$tmp/src.tar.gz" -C "$UPSTREAM_DIR" --strip-components=1

# Build only the upstream Python CLI in its own venv. We deliberately do NOT run
# upstream's interactive installer / host-check, so no host fix can be applied.
python3 -m venv "$UPSTREAM_DIR/.venv"
"$UPSTREAM_DIR/.venv/bin/pip" install -q --upgrade pip
if [ -f "$UPSTREAM_DIR/pyproject.toml" ] || [ -f "$UPSTREAM_DIR/setup.py" ]; then
    "$UPSTREAM_DIR/.venv/bin/pip" install -q "$UPSTREAM_DIR"
elif [ -f "$UPSTREAM_DIR/requirements.txt" ]; then
    "$UPSTREAM_DIR/.venv/bin/pip" install -q -r "$UPSTREAM_DIR/requirements.txt"
fi

echo "done. upstream CLI expected at: $UPSTREAM_DIR/.venv/bin/osx-next-cli" >&2
echo "next: ./osx-addon preflight" >&2
