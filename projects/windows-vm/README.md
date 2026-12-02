# Pinned-CPU Windows VM

Same VM as the one `omarchy-windows-vm` installed — same disk (`~/.windows/data.img`),
same MAC, same SMBIOS serial — but started with a **fixed CPU model and a fixed
SMBIOS UUID** instead of `-cpu host` / a random per-boot UUID, and with
**Secure Boot + a vTPM 2.0** so the guest is a supported Windows 11 machine.

```
docker-compose.yml   the VM definition (PASSWORD comes from .env, gitignored)
vm.sh                launch | up | down | rdp | console | status | verify | guest-info
```

This lives in the `oma-malleations` repo as tracked work, not as a malleation —
it is not wired into `install.sh` and nothing here is symlinked into
`~/.config/`. See `../../README.md` for how it fits with the rest.

## Why this exists

Windows activation fingerprints the *machine it sees*. Almost all of that machine
travels with the VM files (SMBIOS serial, MAC `02:4F:C1:30:33:09`, the 64 GiB
disk, the UEFI NVRAM), but two things did **not**:

| | omarchy default | here |
|---|---|---|
| CPU | `-cpu host` → guest = your actual i7‑1165G7, with the host's feature set | `-cpu Skylake-Client-v3` **reported as an 8th gen i7‑8700** (`model=158`) → fixed identity on every host, and on Microsoft's supported list |
| SMBIOS UUID | QEMU randomises it on every start (`-uuid` was not set) | `7f5eec16-dea3-4754-8d6a-20d942d8b62d` |
| L3 cache size | reported from the host | not reported (`-l3-cache`), so it can't vary |
| Firmware / TPM | plain OVMF, no vTPM, Secure Boot off | `windows_secure`: Microsoft-key OVMF with Secure Boot (`smm=on`) + vTPM 2.0 |
| Everything else | — unchanged — | — unchanged — |

Result: the guest machine's CPU identity and UUID are now identical on any
x86_64 host that supports Skylake-class features (Intel Broadwell+ / AMD Zen+),
so moving `data.img` to another PC is (from Windows' point of view) a move of the
same machine with the same processor.

Note that this *also* fixes something that was broken regardless of moving: with
`-cpu host` + no `-uuid`, Windows saw a new System UUID on every boot.

## Why the CPU is reported as an i7‑8700

Windows 11's compatibility check compares the guest's CPUID **family/model**
against Microsoft's list, and only Intel 8th gen+ is on it. QEMU's
`Skylake-Client` is family 6 / **model 94** = 6th gen, so Windows was right on its
own terms — that model is not a supported Windows 11 CPU, whatever the VM can
actually do.

QEMU has no newer *client* model than Skylake (everything newer in
`qemu-system-x86_64` is a Xeon server model with AVX‑512, which would not start on
an AMD or older Intel host). But Coffee Lake (8th gen) is a Skylake refresh with
the **same client ISA** — no AVX‑512, no new instructions. So the honest fix is
to keep the Skylake‑Client‑v3 feature set and only change what the CPU calls
itself:

```yaml
CPU_FLAGS: "-l3-cache,model=158,stepping=10,model-id=Intel(R)_Core(TM)_i7-8700_CPU_@_3.20GHz"
```

- `model=158` / `stepping=10` = Coffee Lake‑S, i.e. a real i7‑8700 (`model` max is
  0xFF, so this is a plain QEMU CPU property).
- `model-id` is the brand string. It has underscores instead of spaces because
  qemus/qemu builds `ARGS` as one string and word-splits it on exec — a brand
  string with spaces would arrive at QEMU as five separate arguments.
- Nothing is claimed that the VM cannot do: the guest still exposes exactly the
  Coffee Lake client feature set. Portability to other hosts is unchanged.

After a restart, inside Windows:

```powershell
wmic cpu get Name         # Intel(R)_Core(TM)_i7-8700_CPU_@_3.20GHz
Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors
```

The brand string is what Windows *displays*; the pass/fail decision uses the
CPUID model, so the CPU line in PC Health Check should now be fine.

## Secure Boot and the vTPM (`BOOT_MODE: windows_secure`)

Windows 11 also requires TPM 2.0 and Secure Boot, and this VM originally had
neither (installed with both checks bypassed). The compose now sets:

```yaml
BOOT_MODE: "windows_secure"
```

qemus/qemu expands that into SMM on (required for Secure Boot), the Microsoft-key
OVMF (`OVMF_CODE_4M.ms.fd`), and a vTPM 2.0 via `swtpm` (`-device tpm-tis`).
Because boot modes are file-isolated, all of this lands **next to** the old
firmware rather than replacing it:

| file | meaning |
|---|---|
| `windows_secure.rom` / `windows_secure.vars` | Secure Boot OVMF + its NVRAM (created on first start) |
| `windows_secure.tpm` | **vTPM 2.0 state — the TPM's endorsement key** |
| `windows.rom` / `windows.vars` | the old plain-OVMF state, left untouched |

So reverting is free: delete the `BOOT_MODE` line, restart, and the VM is back on
the old firmware state (that also reverts the identity, so only do it before
activation).

The TPM identity is the contents of `windows_secure.tpm`. It is genuinely
random and generated once — treat it like part of the machine, never delete or
regenerate it (that is a hardware change: new TPM EK). It lives inside `~/.windows`,
so copying that directory carries it along.

What to expect on the first boot into secure mode:

- The guest boots from a fresh NVRAM. There is no saved boot entry yet, so OVMF
  falls back to the ESP's standard loader — Windows writes both
  `\EFI\Microsoft\Boot\bootmgfw.efi` and the removable-media copy
  `\EFI\Boot\bootx64.efi`, so it should boot on its own. Watch the first start
  with `vm.sh launch -k` or `vm.sh console` rather than blind.
- Windows will see a brand-new TPM 2.0 and may ask for one restart while it
  initialises it. `msinfo32` should then show *Secure Boot State: On* and TPM
  2.0 present.
- Only after that is it worth running PC Health Check again: CPU ✅ (8th gen),
  TPM 2.0 ✅, Secure Boot ✅, RAM/disk ✅.
- BitLocker becomes possible at all (before, there was no TPM; now it can unlock
  transparently — but note the guest disk does not support hibernation, S3/S4 are
  disabled).

If the guest fails to reach Windows after this change, `vm.sh guest-info` shows
the firmware/boot output, and the revert above gets you back to a known-good
state in one restart.

## Performance cost

Hardware acceleration is unchanged — this is still KVM, the guest executes
natively. Pinning only hides CPUID features the host has but the pinned model
does not:

- AVX‑512 family (F/VL/BW/DQ/CD, VBMI/VBMI2, VNNI, BITALG, VPOPCNTDQ, IFMA), GFNI, VAES, VPCLMULQDQ
- SHA‑NI, MOVDIRI/MOVDIR64B, WAITPKG, CLDEMOTE, LA57 (5-level paging), PKU, SGX, SERIALIZE/TSXLDTRK

Extras that `-cpu host` also gave you and that are now dropped: host L3 size
(cosmetic) and non-migratable TSC stuff.

Practical impact on Windows: **0–3%, usually not measurable** for office,
browsers, IDEs, Electron, and most games — those are AVX2 at most, and AVX2 is
still exposed. You only notice it in AVX‑512-vectorised workloads: some video
encoders/transcoders, ML/numpy-style libraries, RPCS3 and similar emulators,
scientific code. The bigger performance factor in this VM is the 2 vCPUs out of
your 8 threads, not the CPU model.

Keep in mind the guest will now introduce itself as
`Intel Core Processor (Skylake, IBRS, no TSX)` (family 6 / model 94) in Task
Manager and `wmic cpu get name`. That is expected and is the whole point.

## Troubleshooting

**`ERRINFO_LOGOFF_BY_USER (0x0000000C)` — the window opens and vanishes after a
second or two.** Windows accepted the logon and then logged the session off.
Almost always one of:

- you connected while the guest was still booting (the readiness race above —
  fixed in `vm.sh`, so just use `vm.sh launch`/`vm.sh rdp`);
- the guest's *console* session is in the way. Windows 11 client allows only one
  interactive session, and dockur auto-logs-in the same account on the console at
  boot. RDP takes that session over — but if the web console (noVNC) is open and
  logged in, the two fight. Close the browser console tab while using RDP.

Check the guest is actually serving RDP before blaming the client:

```bash
~/Develop/oma-malleations/projects/windows-vm/vm.sh status      # "guest RDP: answering on 127.0.0.1:3389"
openssl s_client -connect 127.0.0.1:3389 -brief </dev/null   # expect TLSv1.3 + CN=<windows hostname>
```

That handshake reaches Windows itself, not docker's port proxy, so it is a real
liveness test (it worked at `21:52` while RDP sessions were still being rejected).

**RDP refused on first start but fine afterwards** is the same race; nothing is
wrong with the pinned CPU — confirm with `vm.sh verify`.

**PC Health Check says "processor isn't supported".** See "Why the CPU is
reported as an i7‑8700" above. If it still complains about the CPU after a
restart, check that the override actually reached QEMU:

```bash
~/Develop/oma-malleations/projects/windows-vm/vm.sh verify   # must print both: Skylake-Client-v3 and model=158
```

The remaining complaints (TPM 2.0, Secure Boot) are real and unrelated to the
CPU model.

## One-time switch (do this before activating Windows)

```bash
# 1. Shut the current VM down properly (or Start > Shut down inside Windows)
omarchy-windows-vm stop

# 2. Make sure it is really gone; both launchers share the same disk,
#    so two containers at once would corrupt data.img
omarchy-windows-vm status          # should say NOT running
sudo docker ps -a | grep -i windows   # should be empty

# 3. Start it with the pinned CPU
~/Develop/oma-malleations/projects/windows-vm/vm.sh up

# 4. Confirm the whole identity and the secure-boot setup reached QEMU
~/Develop/oma-malleations/projects/windows-vm/vm.sh verify
#   -cpu Skylake-Client-v3,kvm=on,...,model=158,stepping=10,model-id=Intel(R)_Core(TM)_i7-8700_CPU_@_3.20GHz
#   -machine type=q35,smm=on,...
#   -uuid 7f5eec16-dea3-4754-8d6a-20d942d8b62d
#   -smbios type=1,serial=...
#   -tpmdev emulator,id=tpm0,chardev=chrtpm
#   OK: pinned CPU feature set 'Skylake-Client-v3' is in use.
#   OK: guest is reported as an 8th gen Core (model=158) - supported by Windows 11.
#   OK: SMM is on, so Secure Boot is possible.
#   OK: vTPM 2.0 attached (-device tpm-tis).
#   OK: Secure Boot firmware in use (/storage/windows_secure.{rom,vars}).
```

The first start in secure mode creates `windows_secure.rom`, `.vars` and `.tpm`
in `~/.windows` and boots from a fresh NVRAM — watch it with `vm.sh launch -k`
rather than starting it blind. Windows may ask for one restart while it
initialises the new TPM.

If step 2 still shows the omarchy container, `vm.sh up` refuses with instructions.
That guard is intentional.

Then, inside Windows (web console <http://127.0.0.1:8006>, or RDP to `127.0.0.1:3389`):

```powershell
Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors
(Get-CimInstance Win32_ComputerSystemProduct).UUID     # 7f5eec16-dea3-4754-8d6a-20d942d8b62d
Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model
```

Restart the VM once (`vm.sh down && vm.sh up`) and re-run those two lines: the
CPU name and UUID must be identical both times. If they are, activate Windows.

## Day-to-day

```bash
~/Develop/oma-malleations/projects/windows-vm/vm.sh launch            # start (if needed) + RDP, auto-stop on close
~/Develop/oma-malleations/projects/windows-vm/vm.sh launch -k         # same, but leave the VM running
~/Develop/oma-malleations/projects/windows-vm/vm.sh up                # start only
~/Develop/oma-malleations/projects/windows-vm/vm.sh rdp               # RDP into an already-running VM
~/Develop/oma-malleations/projects/windows-vm/vm.sh console           # web console in the browser
~/Develop/oma-malleations/projects/windows-vm/vm.sh down              # graceful ACPI shutdown, then removes the container
~/Develop/oma-malleations/projects/windows-vm/vm.sh status
~/Develop/oma-malleations/projects/windows-vm/vm.sh verify
~/Develop/oma-malleations/projects/windows-vm/vm.sh guest-info        # last boot log if it refuses to start
```

## Connecting (RDP / web console)

`vm.sh launch` is a faithful copy of what `omarchy-windows-vm launch` did, so
you lose nothing by switching:

1. Starts the container if it isn't running.
2. Waits until the **guest's own RDP listener answers** — a TLS handshake to
   `127.0.0.1:3389` must complete (3 min timeout), then a 5 s settle.
   Deliberately *not* dockur's `Windows started successfully` log line: dockur
   emits that from the QEMU serial console the moment the firmware hands off to
   the Windows bootloader, i.e. a few seconds after start, while the guest is
   still booting. Connecting at that point gets the session logged off
   immediately with `ERRINFO_LOGOFF_BY_USER` (see Troubleshooting).
3. Runs `xfreerdp3` fullscreen against `127.0.0.1:3389` with the same options
   omarchy used — `/dynamic-resolution`, `/gfx:AVC444`, `/sound`, `/microphone`,
   `/clipboard`, `/cert:ignore`, `-grab-keyboard`, a sticky float bar, and
   `/scale:140` or `/scale:180` chosen from your focused Hyprland monitor scale.
4. If the session still ends with `ERRINFO_LOGOFF_BY_USER`, waits 8 s and
   reconnects once, instead of making you retype the command.
5. Stops the container when the RDP window closes, unless you passed `-k`.

Details worth knowing:

- **Credentials** come from `~/.config/windows/credentials` (the 0600 file
  omarchy wrote at install time) — same Windows user/password as before.
- The password is piped into FreeRDP via `/args-from:stdin`, never put on the
  command line: `/proc/<pid>/cmdline` is world-readable, so `/p:…` would expose
  it to every local user for the whole session.
- `KRB5_CONFIG` is pointed at `~/.config/windows/krb5.conf` (dns lookups off).
  Without it FreeRDP 3 tries Kerberos against MIT's sample realm before NTLM and
  can stall ~23 s and never open a window when offline.
- RDP is bound to `127.0.0.1:3389` only, so nothing is reachable from the
  network. Nothing listens on a LAN address.
- **Fallback, no FreeRDP needed:** `vm.sh console` opens <http://127.0.0.1:8006>
  (dockur's noVNC console, this is what you used during installation). `PROTECT`
  is on, so the web UI asks for the same Windows credentials. This also works
  when you need to see the guest before it is done booting (e.g. a repair boot).
- If `xfreerdp3` is missing, `launch` tells you to run `omarchy-pkg-add freerdp`
  and keeps the VM running so you can use the web console instead.

**Do not use `omarchy-windows-vm launch` any more** — it runs the same disk with
`-cpu host` and a random UUID, i.e. a hardware change for Windows (and its
container name is protected only by the `vm.sh up` guard). If you want a desktop
launcher/keybinding, point it at `~/Develop/oma-malleations/projects/windows-vm/vm.sh up`.

Files stay where they were: `~/.windows/` (disk, UEFI NVRAM, MAC) and
`~/Windows/` (the `Z:` / `Shared` folder).

## After activation: keep this frozen

Changing any of these is a hardware change that can require reactivation:

- `CPU_MODEL`, `CPU_FLAGS` (incl. `model=`/`model-id=`), `UUID`, `MAC`
- `BOOT_MODE` / the `windows_secure.*` firmware state and especially the vTPM
  state `windows_secure.tpm`
- `CPU_CORES` (vCPU count/topology), `RAM_SIZE`, `DISK_SIZE`
- the `dockurr/windows` image version (QEMU/machine defaults can change ACPI details)

To make the last one reproducible, pin the image digest you have now:

```bash
sudo docker image inspect --format '{{index .RepoDigests 0}}' dockurr/windows
# then replace `image: dockurr/windows` with e.g.
#   image: dockurr/windows@sha256:...
```

## Moving the VM to another PC

1. `vm.sh down` on this machine (never copy a running disk).
2. Copy, to the *same username's* home on the other machine: `~/.windows`
   (this includes `data.img`, `windows_secure.vars` and the vTPM state
   `windows_secure.tpm`), `~/Windows` (optional, just the shared folder) and this
   folder `~/Develop/oma-malleations/projects/windows-vm`. `docker-compose.yml`
   holds **no** secret: the password is interpolated from `$WINDOWS_PASSWORD`, so
   recreate the gitignored `.env` there (`chmod 600` it) instead of reusing the
   one from the other machine if the password differs. Copying `~/.windows`
   wholesale is the point —
   leaving `windows_secure.tpm` behind means the guest wakes up with a different
   TPM.
3. On the other machine: `sudo pacman -S docker docker-compose` (or just run
   `omarchy-windows-vm install` once and cancel, so docker is set up), then
   `~/Develop/oma-malleations/projects/windows-vm/vm.sh up`.
4. Expect it may ask to reactivate if the previous host was a different CPU
   family — with a retail key linked to your Microsoft account, Activation >
   Troubleshoot > "I changed hardware recently" renews it. Copy back and forth
   as often as you like; the identity stays the same, only the *host CPU below
   the VM* differs while the guest still sees the pinned i7‑8700 and its own TPM.

If QEMU refuses to start on the other machine with
`host doesn't support requested feature: CPUID...`, that host is older or AMD
than the pinned feature set needs. Keep the identity flags and append to them —
dropping them is itself a CPU change:

- Skip only the strict check:
  `CPU_FLAGS: "-l3-cache,model=158,stepping=10,model-id=Intel(R)_Core(TM)_i7-8700_CPU_@_3.20GHz,check=off"`.
  Only do this on hosts you trust to still support AVX2/FMA/BMI2 (any 2015+ Intel,
  any Zen+ AMD); otherwise the guest may hit an illegal instruction.
- On AMD hosts, `-spec-ctrl` is the usual culprit: same string with
  `-spec-ctrl` appended instead.

Either way it is a CPU change for Windows, so do it before activation, and do
not flip between machines with different flags afterwards. `vm.sh verify` must
keep printing all five OK lines.

## Reverting

```bash
~/Develop/oma-malleations/projects/windows-vm/vm.sh down
omarchy-windows-vm launch
```

That restores `-cpu host` + random UUID. After activation this is a hardware
change; do it before activating, or accept a possible reactivation.

## Alternative: Windows 11 Home without docker (libvirt + virt-manager + SPICE)

Everything above is for the *existing* Pro guest on `data.img`. If the goal is a
**Windows 11 Home** guest (e.g. to use a Home key), docker/dockur is the wrong
tool: there is no supported Pro → Home downgrade (`dism /online /set-edition` is
upgrade-only), so it needs a fresh install — and the ISO dockurr used is already
gone (it deletes it after installing; `~/.windows/` has no `.iso`).

For that, use **libvirt + virt-manager** instead of a container, and **SPICE**
instead of RDP. Nothing here touches `data.img`, `vm.sh` or the docker setup —
they are two independent VMs and can coexist.

### Why this stack

| | dockurr/dockur (this repo's Pro VM) | libvirt (Home VM) |
|---|---|---|
| Layer | root container + docker + entrypoint scripts | one daemon, packages from Arch `extra` |
| TPM 2.0 / Secure Boot | hand-written `BOOT_MODE` + `windows_secure.{rom,vars}` | `<tpm>` element / firmware features, swtpm managed by libvirt |
| Console | web VNC on `127.0.0.1:8006` | virt-manager / virt-viewer, native SPICE |
| Snapshots | none | `virsh snapshot-create-as` |
| Disk | `~/.windows/data.img` | its own qcow2 |

**SPICE replaces RDP and is better for a local desktop:** clipboard, dynamic
resolution, audio, folder sharing, no exposed 3389. Windows 11 **Home has no RDP
host** (`vm.sh rdp` / `vm.sh launch` cannot work against it) — with SPICE that
gap stops mattering. Home's other missing pieces (BitLocker management,
Hyper-V, Group Policy, Remote Desktop) are unrelated to a local desktop VM.

### 1. Install (one time)

```bash
sudo pacman -S --needed qemu-full libvirt virt-install virt-manager edk2-ovmf swtpm dnsmasq
yay -S --needed virtio-win              # AUR; installs the virtio drivers ISO
sudo systemctl enable --now libvirtd.service
sudo virsh net-start default && sudo virsh net-autostart default
sudo usermod -aG libvirt,kvm "$USER"    # then log out and back in
```

`libvirt` group membership is effectively root access to VMs — that is the price
of not running docker. (`/dev/kvm` is already `crw-rw-rw-` on this machine, so the
`kvm` group is only belt-and-braces.)

Then download the **consumer multi-edition** Windows 11 ISO (Home is inside it;
the Pro install came from the same kind of ISO via a generic key) from
<https://www.microsoft.com/software-download/windows11> — `~/Downloads/Win11.iso`.

### 2. Create the VM

```bash
mkdir -p /home/sral/VMs && chattr +C /home/sral/VMs    # btrfs: no CoW/compress on qcow2
virt-install --name win11home --osinfo win11 --machine q35 \
  --cpu Skylake-Client-v3,check=none \
  --memory 8192 --vcpus 4 \
  --boot firmware=efi,firmware.feature0.name=secure-boot,firmware.feature0.enabled=yes,\
firmware.feature1.name=enrolled-keys,firmware.feature1.enabled=yes \
  --tpm backend.type=emulator,backend.version=2.0,model=tpm-crb \
  --disk /home/sral/VMs/win11home.qcow2,size=64,format=qcow2,bus=virtio,cache=none,discard=unmap \
  --cdrom ~/Downloads/Win11.iso \
  --disk /usr/share/virtio-win/virtio-win.iso,device=cdrom,readonly=on \
  --network network=default,model=virtio \
  --graphics spice --video model=qxl --channel spicevmc --sound ich9 \
  --noautoconsole
```

8 GB / 4 vCPU is comfortable on this host (31 GB RAM, 8 threads). Console:
`virt-manager`, or `virt-viewer win11home`, or `virsh domdisplay win11home`.

`chattr +C` must happen **before** the disk is created: `/home` is btrfs with
`compress=zstd:3` + CoW, and a qcow2 on that writes terribly.

### 3. The CPU spoof does not port — pick one

libvirt owns `-cpu`, so the `model-id=...i7-8700...` brand string **cannot** be
passed. The pinned *feature* set still can; the reported *model* is the choice:

- `--cpu Skylake-Client-v3` (as above) — portable, same feature set as this
  repo's fork. Reports model 94 = Skylake, so Win11 **Setup refuses**: "This PC
  can't run Windows 11". Bypass once at Setup: `Shift+F10` → `regedit` →
  `HKLM\SYSTEM\Setup\LabConfig` → DWORD `BypassCPUCheck=1` → Back → Next.
  TPM and Secure Boot checks still pass for real. PC Health Check shows the CPU
  line red.
- `--cpu host` — the CPU check passes (Tiger Lake is supported), but the guest's
  identity is now *this laptop*, so moving the qcow2 elsewhere is a hardware
  change again.
- Need the i7‑8700 spoof **and** portability? Then stay on plain QEMU: a short
  `home-vm.sh` reusing the validated args from this README (`-cpu ...model=158`,
  `-smbios uuid=`, `OVMF_CODE.secboot.4m.fd` + own vars, `-tpmdev emulator`
  against a `swtpm socket`). No daemon, no group membership, but it is bespoke
  code to maintain.

### 4. During Setup

1. `Shift+F10` → the `BypassCPUCheck` edit above, then Back → Next.
2. "Load driver" → virtio-win CD → `amd64\w11\viostor` (disk), then `NetKVM`.
3. Choose **Windows 11 Home** and enter the Home key when asked (with a consumer
   ISO the key selects the edition) — or skip and activate later.
4. 24H2's OOBE wants internet + a Microsoft account. For a local account:
   `Shift+F10` → `start ms-cxh:localonly` (`BYPASSNRO` no longer works in 24H2).

### 5. After first login

- `virtio-win-guest-tools.exe` from the virtio-win CD (drivers + QEMU guest agent).
- Then the SPICE agent for clipboard / dynamic resize / folder sharing:
  `spice-guest-tools-*.exe` from <https://www.spice-space.org/download/windows/>
  (the virtio-win tools do not ship vdagent).
- Verify: `slmgr /dlv` → `RETAIL`, `slmgr /xpr` → activated. A Home key can never
  activate Pro (`0xC004F050`), which is the whole reason for this separate VM.

### 6. Day-to-day

```bash
virsh start win11home
virt-viewer win11home
virsh autostart win11home                      # start at boot
virsh snapshot-create-as win11home clean        # rollback point before breaking things
virsh shutdown win11home
```

Do **not** set `RAM_SIZE`/`CPU_CORES`-equivalent fields on the Pro VM and this one
to fight over memory at boot — 8 GB + 8 GB on 31 GB is fine, but that is the
budget to watch.
