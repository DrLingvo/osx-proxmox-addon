#!/usr/bin/env bash
# install.sh — prepare upstream osx-proxmox-next as a dependency of osx-addon.
# Version: 0.1.3
#
# Runs as self-contained automation, in ordered blocks:
#   1. dependencies — check and (by default) auto-install missing apt packages
#      (curl, tar, python3, python3-venv) so you do not chase deps by hand
#   2. download     — fetch the pinned upstream tarball via curl (no git needed)
#   3. install      — build the upstream Python CLI in its own venv
#   4. verify       — confirm the upstream CLI is present and runnable
#
# It applies NO host fixes: no kernel cmdline, no ignore_msrs, no gpu-setup,
# no VM changes, and it does not touch the Intel IGD.

set -euo pipefail

# ============================================================================
# CONFIG BLOCK
# ============================================================================
INSTALL_VERSION="0.1.3"
UPSTREAM_REPO="${UPSTREAM_REPO:-https://github.com/lucid-fabrics/osx-proxmox-next}"
UPSTREAM_REF="${UPSTREAM_REF:-main}"        # pin to a tag/commit for reproducibility
UPSTREAM_DIR="${UPSTREAM_DIR:-/opt/osx-proxmox-next}"
AUTO_APT="${AUTO_APT:-1}"                    # 1 = auto-install missing apt deps; 0 = only report
# ============================================================================

printf '=== osx-addon install.sh v%s ===\n' "$INSTALL_VERSION" >&2
die() { printf '[install:ERROR] %s\n' "$*" >&2; exit 1; }
say() { printf '[install] %s\n' "$*" >&2; }

[ "$(id -u)" = 0 ] || die "run as root on the Proxmox host"

# --- Block 1: dependencies --------------------------------------------------
say "block 1/4: checking dependencies"
venv_ok() { python3 -c 'import ensurepip' >/dev/null 2>&1; }

need=()
command -v curl >/dev/null 2>&1 || need+=(curl)
command -v tar  >/dev/null 2>&1 || need+=(tar)
command -v python3 >/dev/null 2>&1 || need+=(python3)
if ! venv_ok; then
    need+=(python3-venv)
    pyver="$(python3 -c 'import sys;print("%d.%d"%sys.version_info[:2])' 2>/dev/null || true)"
    [ -n "$pyver" ] && need+=("python${pyver}-venv")
fi

if [ "${#need[@]}" -gt 0 ]; then
    say "missing: ${need[*]}"
    if [ "$AUTO_APT" = 1 ] && command -v apt-get >/dev/null 2>&1; then
        say "installing via apt (set AUTO_APT=0 to disable)"
        apt-get update -qq || true
        DEBIAN_FRONTEND=noninteractive apt-get install -y "${need[@]}" \
            || die "apt install failed for: ${need[*]} — install manually and re-run"
    else
        die "install these and re-run (or set AUTO_APT=1): apt-get install -y ${need[*]}"
    fi
fi
venv_ok || die "python venv still unavailable (ensurepip missing) after dependency step"
say "dependencies OK"

# --- Block 2: download ------------------------------------------------------
say "block 2/4: downloading upstream ($UPSTREAM_REF) via curl"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/src.tar.gz" "$UPSTREAM_REPO/archive/$UPSTREAM_REF.tar.gz" \
    || die "download failed: $UPSTREAM_REPO/archive/$UPSTREAM_REF.tar.gz"
rm -rf "$UPSTREAM_DIR"; mkdir -p "$UPSTREAM_DIR"
tar xzf "$tmp/src.tar.gz" -C "$UPSTREAM_DIR" --strip-components=1

# --- Block 3: install -------------------------------------------------------
say "block 3/4: building upstream CLI in a venv"
python3 -m venv "$UPSTREAM_DIR/.venv" || die "venv creation failed"
"$UPSTREAM_DIR/.venv/bin/pip" install -q --upgrade pip
if [ -f "$UPSTREAM_DIR/pyproject.toml" ] || [ -f "$UPSTREAM_DIR/setup.py" ]; then
    "$UPSTREAM_DIR/.venv/bin/pip" install -q "$UPSTREAM_DIR" || die "pip install of upstream failed"
elif [ -f "$UPSTREAM_DIR/requirements.txt" ]; then
    "$UPSTREAM_DIR/.venv/bin/pip" install -q -r "$UPSTREAM_DIR/requirements.txt" || die "pip install of requirements failed"
else
    die "upstream has no pyproject.toml/setup.py/requirements.txt in $UPSTREAM_DIR"
fi

# --- Block 4: verify --------------------------------------------------------
say "block 4/4: verifying"
cli="$UPSTREAM_DIR/.venv/bin/osx-next-cli"
if [ ! -x "$cli" ]; then
    say "expected CLI not found at $cli; entry points present:"
    ls -1 "$UPSTREAM_DIR/.venv/bin" >&2 || true
    die "upstream CLI 'osx-next-cli' not found — set OSX_CLI in /etc/osx-addon/config.env to the correct name above"
fi
"$cli" --version >/dev/null 2>&1 || "$cli" --help >/dev/null 2>&1 || die "upstream CLI present but not runnable"
say "verify OK: $cli"
say "ready. next: ./osx-addon preflight   then   ./osx-addon create --vmid <free-id> --macos sequoia --dry-run"
