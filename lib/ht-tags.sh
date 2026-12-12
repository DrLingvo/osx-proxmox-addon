# ht-tags.sh — shared host-tools ownership + locking helper (CONTRACT v2)
# Version: 0.1.0
#
# Sourced by osx-proxmox-addon and reusable by any other host-tools addon
# (realpc-clean-build, pve-intel-gpu, viogpu-custom).
#
# Ownership model (CONTRACT v2):
#   - A VM is "claimed" by an addon via a Proxmox tag in the `ht-` namespace.
#   - Identity tags are MUTUALLY EXCLUSIVE: ht-realpc XOR ht-osx.
#   - Modifier tags STACK on top: ht-vgpu, ht-viogpu.
#   - A VM with NO ht-* tag is a plain VM and is never touched by any addon.
#   - Every mutating operation runs under the shared lock.
#
# This file contains no executable top-level statements; it only defines
# functions. Do not `set -e` here — the caller owns shell options.

HT_LOCK_PATH="${HT_LOCK_PATH:-/run/lock/pve-host-tools.lock}"
HT_LOCK_WAIT="${HT_LOCK_WAIT:-60}"

# Known tag classes.
HT_IDENTITY_TAGS="ht-realpc ht-osx"
HT_MODIFIER_TAGS="ht-vgpu ht-viogpu"

# ht_log LEVEL MESSAGE...  -> stderr
ht_log() { local lvl="$1"; shift; printf '[ht-tags:%s] %s\n' "$lvl" "$*" >&2; }
ht_die() { ht_log ERROR "$*"; return 1; }

# ht_with_lock CMD...  -> run CMD under the shared exclusive lock.
# Fails without side effects if the lock cannot be taken within HT_LOCK_WAIT.
ht_with_lock() {
    local fd
    exec {fd}>>"$HT_LOCK_PATH" || { ht_log ERROR "cannot open lock $HT_LOCK_PATH"; return 1; }
    if ! flock -w "$HT_LOCK_WAIT" "$fd"; then
        ht_log ERROR "could not acquire $HT_LOCK_PATH within ${HT_LOCK_WAIT}s"
        exec {fd}>&-
        return 1
    fi
    local rc=0
    "$@" || rc=$?
    exec {fd}>&-
    return $rc
}

# _ht_raw_tags VMID -> prints the raw value of the `tags:` line, or empty.
_ht_raw_tags() {
    qm config "$1" 2>/dev/null | awk -F': ' '/^tags:/{print $2; exit}'
}

# ht_get_tags VMID -> prints current ht-* and foreign tags, one per line.
ht_get_tags() {
    _ht_raw_tags "$1" | tr ';,' '\n' | sed '/^$/d'
}

# ht_has_tag VMID TAG -> exit 0 if the VM carries TAG.
ht_has_tag() {
    ht_get_tags "$1" | grep -qx -- "$2"
}

# ht_identity_of VMID -> prints realpc | osx | "" (empty if unclaimed identity).
ht_identity_of() {
    local t
    for t in $(ht_get_tags "$1"); do
        case "$t" in
            ht-realpc) echo realpc; return 0 ;;
            ht-osx)    echo osx;    return 0 ;;
        esac
    done
    echo ""
}

# _ht_write_tags VMID TAG...  -> set the VM tag list to exactly the given tags.
# Internal: caller must already hold the lock.
_ht_write_tags() {
    local vmid="$1"; shift
    local joined
    joined="$(printf '%s;' "$@" | sed 's/;$//')"
    qm set "$vmid" --tags "$joined" >/dev/null
}

# ht_add_tag VMID TAG  -> add TAG, preserving every existing tag. Idempotent.
# Caller must hold the lock.
ht_add_tag() {
    local vmid="$1" tag="$2"
    local -a tags=()
    local t
    while IFS= read -r t; do [ -n "$t" ] && tags+=("$t"); done < <(ht_get_tags "$vmid")
    for t in "${tags[@]:-}"; do [ "$t" = "$tag" ] && return 0; done
    tags+=("$tag")
    _ht_write_tags "$vmid" "${tags[@]}"
}

# ht_remove_tag VMID TAG  -> remove TAG, preserving every other tag. Idempotent.
# Caller must hold the lock.
ht_remove_tag() {
    local vmid="$1" tag="$2"
    local -a keep=()
    local t
    while IFS= read -r t; do
        [ -n "$t" ] && [ "$t" != "$tag" ] && keep+=("$t")
    done < <(ht_get_tags "$vmid")
    if [ "${#keep[@]}" -eq 0 ]; then
        qm set "$vmid" --delete tags >/dev/null 2>&1 || qm set "$vmid" --tags "" >/dev/null
    else
        _ht_write_tags "$vmid" "${keep[@]}"
    fi
}

# ht_claim_identity VMID ADDON   (ADDON = realpc|osx)
# Writes the identity tag for ADDON. Refuses if a DIFFERENT identity owns the VM.
# Takes the lock itself.
ht_claim_identity() {
    local vmid="$1" addon="$2" tag
    case "$addon" in
        realpc) tag=ht-realpc ;;
        osx)    tag=ht-osx ;;
        *) ht_die "unknown identity addon: $addon"; return 1 ;;
    esac
    ht_with_lock bash -c '
        vmid="$1"; addon="$2"; tag="$3"
        cur="$(ht_identity_of "$vmid")"
        if [ -n "$cur" ] && [ "$cur" != "$addon" ]; then
            ht_log ERROR "VM $vmid already owned by ht-$cur; refusing to also claim $tag (single identity owner)"
            exit 2
        fi
        ht_add_tag "$vmid" "$tag"
        ht_log INFO "VM $vmid claimed as $tag"
    ' _ "$vmid" "$addon" "$tag"
}

# ht_require_owner VMID TAG  -> exit 0 only if the VM carries TAG; else error.
ht_require_owner() {
    local vmid="$1" tag="$2"
    if ! ht_has_tag "$vmid" "$tag"; then
        ht_die "VM $vmid is not claimed by $tag (owner=$(ht_identity_of "$vmid" | sed 's/^$/none/')); run claim first"
        return 1
    fi
    return 0
}

# Export the functions so they are visible inside `bash -c` subshells above.
export -f ht_log ht_die ht_identity_of ht_get_tags ht_has_tag ht_add_tag ht_remove_tag _ht_raw_tags _ht_write_tags 2>/dev/null || true
