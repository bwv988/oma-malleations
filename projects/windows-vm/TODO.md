# TODO — Windows VM in Omarchy

**Tracked in** `~/Develop/oma-malleations/projects/windows-vm/` (repo `bwv988/oma-malleations`, branch `main`) — that repo is public, so the guest password lives in a gitignored `.env`, never in `docker-compose.yml`.

**Continue from session** `01a23816-b705-73cc-b36a-cdf5b23461af`
(2026-12-02, this directory — `pi --resume 01a23816-b705-73cc-b36a-cdf5b23461af`,
log: `~/.pi/agent/sessions/--home-sral-Temp-windows-vm--/2026-12-02T18-49-02-470Z_01a23816-b705-73cc-b36a-cdf5b23461af.jsonl`).
Prior work on activation: session `01a1f4b0-7084-7105-b978-6c9007994abf` (2026-11-19).

Context lives in `README.md`:
- existing pinned-CPU/Pro VM on `data.img` — docker + `vm.sh` (unchanged)
- **“Alternative: Windows 11 Home without docker (libvirt + virt-manager + SPICE)”** —
  the steps agreed in this session, already written down, not yet executed

---

## ⚠️ Decision needed (blocking)

**Do I even need a second (Home) VM?** Both options below are live; pick one before
installing anything.

| | A. Stay with the existing Pro VM, unactivated | B. Build the Home VM |
|---|---|---|
| Cost | €0 | Home key already bought; ~7 GB ISO + ~30 min install |
| Software install / use | ✅ works fine | ✅ works |
| Windows Update (security) | ✅ | ✅ |
| RDP host (what `vm.sh` is built around) | ✅ Pro — licensing does not gate it | ❌ Home has no RDP host → SPICE instead |
| Personalisation (wallpaper, colours, themes, lock screen, Start) | ❌ blocked while unactivated | ✅ |
| Watermark + activation nag | ❌ bottom-right watermark, periodic prompts | ✅ clean |
| Extra work | none | new stack (libvirt), new install, CPU-check bypass or `--cpu host` |
| Identity / portability | already pinned (fixed UUID/CPU/TPM) | pinned too, but CPU spoof does not port to libvirt (see README §3) |

**A is correct if the VM is a tool** — install software, run it, update it, RDP in.
Unactivated Windows 11 Pro is a fully usable OS: it runs indefinitely, installs and
runs software normally, keeps getting security updates, and keeps RDP. Only
*personalisation* and the cosmetic bits are withheld (plus a watermark and the
occasional "activate Windows" reminder). Nothing expires.

**B is only worth it if I want it to feel like my machine** — my wallpaper, my
theme, my lock screen. That is literally all the Home key buys here. It does not
buy more functionality; Pro (even unactivated) is a superset of Home.

Decision: ☐ A — keep Pro unactivated (no Home VM, delete/keep this plan as reference)
          ☐ B — build the Home VM from README §Alternative
          ☐ C — buy a retail Pro key and activate the existing VM instead (best of both,
                 costs money; see the 2026‑11‑19 session for why retail and not OEM)

---

## Open questions to settle before any install (option B)

- ☐ Which CPU line do I take, and do I care about moving the qcow2 to another PC?
      `--cpu Skylake-Client-v3` + `BypassCPUCheck` (portable, PC Health Check red)
      vs `--cpu host` (check green, identity tied to this laptop)
      vs a bespoke `home-vm.sh` on plain QEMU that keeps the i7‑8700 spoof
      (see README §3 — libvirt cannot pass `model-id`)
- ☐ Is the Home key retail or OEM? Retail can move with the image, OEM cannot.
      (`slmgr /dlv` → Description line, once installed.)
- ☐ Do I keep the unactivated Pro VM afterwards, or delete `data.img` (47 GB used)?
      It is currently the only Windows — do not touch it until the Home VM works.
- ☐ Where do the two VMs' budgets sit? 8 GB + 8 GB on 31 GB RAM is fine; `data.img`
      lives in `~/.windows`, the new one would live in `~/VMs`.

## Steps when option B is chosen

- ☐ `sudo pacman -S --needed qemu-full libvirt virt-install virt-manager edk2-ovmf swtpm dnsmasq`
- ☐ `yay -S --needed virtio-win`
- ☐ `sudo systemctl enable --now libvirtd.service`, `virsh net-autostart default`
- ☐ `sudo usermod -aG libvirt,kvm "$USER"` **+ log out/in** (group is root-equivalent)
- ☐ Download the consumer multi-edition Win11 ISO (~7 GB) — Home is inside it
- ☐ `mkdir -p ~/VMs && chattr +C ~/VMs` **before** creating the qcow2 (btrfs + zstd)
- ☐ `virt-install …` (README §2, incl. `--tpm` + Secure Boot features + SPICE)
- ☐ At Setup: `BypassCPUCheck` (if Skylake-Client), load `viostor`/`NetKVM`,
      choose **Home**, enter the Home key
- ☐ After login: `virtio-win-guest-tools.exe`, then `spice-guest-tools` (vdagent)
- ☐ Verify `slmgr /dlv` → `RETAIL`, `slmgr /xpr` → activated
- ☐ Snapshot a clean baseline: `virsh snapshot-create-as win11home clean`
- ☐ Decide what to do with the Pro VM / `data.img` (keep as fallback first)

## Nice-to-haves (neither path depends on them)

- ☐ Write `home-vm.sh` (launch/up/down/console) mirroring `vm.sh`, if option B lands
      and the bespoke-QEMU variant is chosen
- ☐ Keep this work in the repo as it goes: `projects/windows-vm/` is tracked, so
      commit the Home-VM files there rather than leaving them in `~/Temp`
- ☐ `vm.sh` still reads the password from `~/.config/windows/credentials` for RDP,
      while the compose now takes it from `.env`. If `omarchy-windows-vm` ever
      regenerates that file, re-sync the two by hand.
