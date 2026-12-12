# osx-proxmox-addon

A thin, contract-compliant wrapper around upstream
[lucid-fabrics/osx-proxmox-next](https://github.com/lucid-fabrics/osx-proxmox-next)
that lets a macOS VM run as an **independent Proxmox host-tools addon** next to
`realpc-clean-build`, `pve-intel-gpu` and `viogpu-custom` — without breaking any
of them.

Upstream is embedded **unmodified and pinned**; this repo does not fork it.

## Why a wrapper

Upstream osx-proxmox-next does not know about the shared host-tools contract: it
does not take the lock, does not respect VM ownership, and its host-check can
apply host-wide fixes (e.g. `ignore_msrs`) that conflict with realpc. This
wrapper adds exactly that discipline around the untouched upstream CLI:

- every mutating call runs under `/run/lock/pve-host-tools.lock`;
- it acts only on VMs tagged `ht-osx`; plain VMs are never touched;
- it refuses a VM already owned by `ht-realpc` (single identity owner);
- it **disables** upstream `gpu-setup` / `igpu-install` and makes no host
  kernel/KVM changes;
- macOS VMs run **headless** (noVNC, software framebuffer) — no GPU is assigned.

See [CONTRACT.md](CONTRACT.md) (v2) for the full ownership model.

## GPU note for this host (i7-10700T / UHD 630)

The Intel IGD `00:02.0` belongs to `pve-intel-gpu`. macOS acceleration on
UHD 630 (Comet Lake) is not supported by upstream (its iGPU path starts at
Tiger Lake) and is unreliable in general. So on this host a Mac VM is an
**unaccelerated** environment: fine for CLI/build/background work, not a Mac
desktop replacement. Acceleration would require a supported discrete AMD card
passed through as a separate device.

## Install (Proxmox host, bash)

```bash
git clone https://github.com/DrLingvo/osx-proxmox-addon /opt/osx-proxmox-addon
cd /opt/osx-proxmox-addon
chmod +x osx-addon install.sh
./install.sh            # embeds + pins upstream osx-next; applies NO host fixes
./osx-addon preflight
```

## Usage

```bash
# claim a VM id as a macOS VM (refuses if it is already an ht-realpc VM)
./osx-addon claim 910

# build a headless macOS VM (claim is implicit here too)
./osx-addon create --vmid 910 --macos sequoia --cores 8 --memory 16384 --disk 128

# guarded pass-through to upstream for an owned VM
./osx-addon run --vmid 910 -- post-install
./osx-addon run --vmid 910 -- clone --new-vmid 911

# read-only diagnostics
./osx-addon doctor 910

# release the VM (removes the ht-osx tag)
./osx-addon unclaim 910
```

`gpu-setup` and `igpu-install` are rejected by design on this host.

## Layout

- `osx-addon` — the wrapper CLI (config block + version at top)
- `lib/ht-tags.sh` — shared tag + lock helper (reusable by other addons)
- `install.sh` — pins/embeds upstream, no host fixes
- `config.env` — optional `/etc/osx-addon/config.env` overrides
- `CONTRACT.md` — shared host-tools contract, v2
- `tests/` — offline tests of the tag logic
