# oma-malleations

My Omarchy malleations: the small set of *user-layer* changes that make this
machine mine, kept in git so `omarchy update` can never quietly eat them.

Named after Omarchy's own sales pitch — a malleable OS. Everything here lives in
`~/.config/` or `~/.local/bin/`, nothing in `/usr/share/omarchy/`. The one
exception is fan control: it needs root, so `install.sh` installs a small
root-owned helper, a systemd guard, a `fan_control=1` module option and a
three-command NOPASSWD rule under `/usr/local/` and `/etc/`.

## What's in here

| Path | Installs to | What it does |
|---|---|---|
| `bin/fluxfm` | `~/.local/bin/fluxfm` | Plays FluxFM (Berlin) channels in `cliamp`, the TUI player Omarchy ships |
| `bin/omarun` | `~/.local/bin/omarun` | Windows+R "run now" box: `SUPER + R`, type a command, it runs detached and the box closes |
| `bin/winapp` | `~/.local/bin/winapp` | Runs any Windows `.exe` on Proton through `umu-run` + GE-Proton, no wine needed: register an app once (`winapp sol <exe>`), then just `winapp sol` |
| `bin/fancontrol` | `/usr/local/bin/fancontrol` | ThinkPad fan speed from `SUPER + CTRL + ALT + EQUAL` / `MINUS`, with a temperature floor and auto fallback |
| `bin/fancontrol-root` | `/usr/local/lib/oma-malleations/fancontrol-root` | Root half: the only thing allowed to write `/proc/acpi/ibm/fan` |
| `config/hypr/bindings.lua` | `~/.config/hypr/bindings.lua` | `SUPER + R` → Run now, `SUPER + SHIFT + R` → Run again, `SUPER + ESCAPE` → System menu, `CTRL + ALT + LEFT` / `RIGHT` → previous / next desktop, and the fan keys |
| `config/omarchy/extensions/omarchy-menu.jsonc` | `~/.config/omarchy/extensions/omarchy-menu.jsonc` | `SUPER + SPACE` → **FluxFM** (one Enter) and **FluxFM Channels** (15 stations) in the stock About/System slots, then **Run now**, **Run again**, **System** and **Fan control** |
| `config/tmux/oma-malleations.conf` | `~/.config/tmux/oma-malleations.conf` | My tmux deltas over the Omarchy default: `Ctrl+a` prefix, `Shift+arrow` window switching |
| `config/systemd/user/omarchy-sleep-lock.service.d/10-conda-path.conf` | `~/.config/systemd/user/omarchy-sleep-lock.service.d/10-conda-path.conf` | Pins the sleep-lock unit's `PATH` so conda's `dbus-monitor` cannot shadow the system one — **temporary**, delete it once [issue #19331](https://github.com/omacom/omarchy/issues/19331) is fixed |
| `system/systemd/system-sleep/90-oma-malleations-bluetooth-reset` | `/usr/lib/systemd/system-sleep/90-oma-malleations-bluetooth-reset` | Resets the AX201 radio after a hibernate resume, which otherwise comes back wedged: Bluetooth cannot be switched on from the bar and nothing says why — see [Bluetooth after hibernation](#bluetooth-after-hibernation) |
| `system/` | `/etc/systemd/system/`, `/etc/modprobe.d/`, `/etc/sudoers.d/` | Guard unit, `fan_control=1` module option, NOPASSWD rule for the three fan commands (copied as root, never symlinked) |
| `projects/windows-vm/` | – (nothing installed) | Tracked work, not a malleation: the pinned-CPU Windows 11 VM fork — `vm.sh` launcher, compose file, its own README and TODO |
| `install.sh` | – | Idempotent symlink installer with backups; layers the tmux deltas onto the stock file and installs the fan-control root bits |

Menu icons are Material Design glyphs from the Nerd Font the bar resolves
(`fontFamily: monospace` → JetBrainsMono Nerd Font): `md-radio` U+F0439 on
**FluxFM**, `md-radio_tower` U+F043B on **FluxFM Channels**, `md-music_note`
U+F0387 on each channel, `md-run_fast` U+F046E on **Run now**, `md-history`
U+F02DA on **Run again**, and `md-fan` U+F0210 on the **Fan control** rows.
Checked with `fc-list ':charset=f0439'`, `fc-list ':charset=f0210'` and the
font's own glyph names — not guessed, so no tofu boxes.

Menu order is not free: the shell parses the stock menu, then this file on top,
and an id that already exists keeps the **stock** position while ids unique to
this file append after every stock row. So a row can only sit in a stock slot
by taking over that slot's id. The root menu is therefore:

```
Apps Learn Appearance Trigger Setup Install Remove Update
FluxFM (slot 9: `about`, About removed)  FluxFM Channels (slot 10: `system`)
Run now  Run again  System (was slot 10, now id `power`)  Fan control
```

Two things follow. The System submenu answers to route `power` now, so
`SUPER + ESCAPE` / `XF86PowerOff` are rebound in `bindings.lua` and
`omarchy menu summon system` opens the channel list; and its seven rows are
verbatim copies of the stock ones (an override replaces a stock row
field-for-field, so a bare `parent` would blank their icons, actions and
`suspend`/`hibernate` guards) — re-copy them if an update changes them. A stock
`system.*` row added by a future update would land inside **FluxFM Channels**
until it gets the same treatment.

### tmux

Two small changes to Omarchy's stock tmux config, and nothing else:

| Stock | Mine |
|---|---|
| prefix `Ctrl+Space`, second prefix `Ctrl+b` | prefix `Ctrl+a`, no second prefix |
| — | `Shift+Left` / `Shift+Right` also switch windows, next to the stock `Alt+Left/Right` |

`Ctrl+a Ctrl+a` still sends a literal `Ctrl+a` to the inner program, and the
stock `send-prefix` binding on the now-unreachable `Ctrl+Space` is unbound so the
`?` keybindings popup shows one row, not two.

**The delta is the whole delta.** Stock and my old config were each loaded into a
throwaway tmux server (`tmux -f /dev/null`, every key table unbound first), and
the full `show-options -g` plus `list-keys -a` output diffed with only the prefix
label normalised. The two were identical, so these lines are everything I had
changed — nothing else was left behind when the file became a snippet.

The snippet **lays over** the stock file rather than replacing it: `install.sh`
keeps `~/.config/tmux/tmux.conf` as the shipped Omarchy default and makes its last
line `source-file ~/.config/tmux/oma-malleations.conf`. So a future Omarchy tmux
config (new bindings, new options) still arrives, and only the two deltas above
live here. `./install.sh` is idempotent: it appends that one line only when it is
missing, then sources the result into the running server.

**Worth knowing:**

- **`~/.config/tmux/tmux.conf` used to be a symlink into `~/Develop/dotfiles`**,
  which kept its own full copy of Omarchy's tmux config. `omarchy refresh tmux`
  runs through `omarchy-refresh-config`, whose `cp -f` **writes through a
  symlink** — so a refresh would have silently edited that repo instead of
  `~/.config/`. `install.sh` now stashes the symlink (it is still a symlink in
  `~/.local/state/oma-malleations/backups/20261108-210031/.config/tmux/`) and
  writes a real stock copy. That dotfiles copy of the tmux config is unused now;
  deleting it, and the install step that links it, is safe.
- **Applying it never kills tmux.** `omarchy-restart-tmux` only runs
  `tmux source-file` when a server is up; there is no `kill-server`, so
  `./install.sh` mid-session leaves every window and the processes in it alone.
- **The `?` popup is honest.** `omarchy-menu-tmux-keybindings` sources the config
  into a throwaway server with every table unbound first, so it shows exactly
  what the snippet does — *including* leftover rows. That is why the replaced
  `C-Space` binding is unbound rather than left to languish unreachable.
- **Recovery round-trip, checked:** `omarchy refresh tmux` restores the stock file
  and drops the include line (prefix back to `Ctrl+Space`); `./install.sh`
  re-appends the line and sources it (`Ctrl+a`, both Shift bindings back).
  `./install.sh status` reports which state the live file is in: `symlink to
  another repo`, `Omarchy default + oma-malleations.conf`, `real file, does not
  source the snippet`, or `missing`.

### Run now

`SUPER + R` opens the Omarchy menu's own input mode — one narrow themed field
(`--width 520`, override with `OMARUN_WIDTH`) — runs what you type, and is gone
before the app maps. Escape runs nothing; a second `SUPER + R` closes the box.

```bash
omarun                  # the box                      SUPER + R
omarun --history        # pick from what you ran      SUPER + SHIFT + R
omarun --list           # the remembered commands, newest first
omarun btop             # no box, just run it (what the menu rows do)
```

What a typed line means, in the order it is tried:

| Typed | Runs |
|---|---|
| `!lazygit` | leading `!` → in the default terminal (`omarchy-launch-tui`) |
| `https://omarchy.org`, `omarchy.org` | URL or bare host → default browser |
| `~/Develop`, `~/.config/hypr` | directory / non-executable file → `xdg-open` |
| `btop`, `cliamp`, `nvim` | desktop entry says `Terminal=true` → the terminal |
| `code ~/proj`, `firefox --new-window` | argv, no shell, via `uwsm-app --` |
| `make \| tee log`, `EDITOR=nvim git log` | shell operators or `VAR=` prefix → `bash -lc` |

So a browser lands in `app-graphical.slice` under systemd exactly like
`SUPER + SHIFT + B` does, and the keypress is never held open by the app:
every launch is `setsid --fork`'d, with its stdout/stderr appended to
`~/.local/state/omarun/run.log` because a detached program has no terminal left
to complain to. A command that cannot be found, or a line with an unbalanced
quote, answers with an Omarchy notification instead of nothing.

History is `~/.local/state/omarun/history`: last 200 commands, newest last,
earlier duplicates dropped. Entries holding a literal tab are kept but not
offered in the picker (tab is the menu's own field separator).

### Windows apps (Proton, no wine)

There is no `wine` on this machine, and none is needed. `umu-launcher` — the
`umu-run` package — is the supported way to run Proton outside Steam, and
Omarchy's gaming setup already left everything else in place:

| Piece | Where |
|---|---|
| `umu-run` | `/usr/bin/umu-run`, umu-launcher 1.4.4 |
| GE-Proton | `~/.local/share/Steam/compatibilitytools.d/GE-Proton11-12-x86_64` |
| Steam Linux Runtime 4 | `~/.local/share/umu/steamrt4` (cached, so this works offline) |

`omarchy-launch-battlenet` is the same four environment variables; `winapp` is
that recipe for any executable, plus one prefix per app name, and it remembers
the executable so a path is given once and never again:

```bash
winapp <app-name> <exe> [args...]   # first time: registers, then runs
winapp <app-name> [args...]         # after that: just the name

winapp --list                       # what is registered, and the prefixes there are
winapp --set <app-name> <exe>       # register/change without running
winapp --forget <app-name>          # forget it (the prefix stays)
winapp --prefix <app-name>          # where that app's prefix lives

winapp sol ~/Games/MS_Solitaire_Windows_XP/sol.exe   # registers + runs
winapp sol                                          # runs it
winapp sol -windowed                                # ...with arguments
MANGOHUD=1 winapp sol                               # with the FPS overlay
```

The registry is one small file per app in `~/.local/state/winapp/apps/`,
holding the executable exactly as given (a unix path is stored absolute, so it
does not depend on the cwd it was registered from) — the same convention
`~/.local/state/omarun/` uses for its history. Deleting that file is what
`--forget` does; the 285 MB prefix in `~/Games/` is left alone.

A name that is registered but whose executable has since been deleted says so,
and `--set` fixes it:

```
winapp: sol is registered to /home/sral/x/sol.exe, which is gone; point it somewhere else:
  winapp --set sol <exe>
```

`winapp --list` shows what is registered plus any prefix that exists without a
registration (Omarchy's own installers leave one, e.g. `battlenet`), which is
also how you find out that a prefix is there before registering it:

```
APP            RUNS
battlenet      (not registered) (prefix /home/sral/Games/battlenet)
solitaire      /home/sral/Games/MS_Solitaire_Windows_XP/sol.exe
```

| Env | Default | Why |
|---|---|---|
| `WINEPREFIX` | `~/Games/<app-name>` | same place Omarchy's own game installers use; one per app so registries cannot collide |
| `PROTONPATH` | `GE-Proton` | the build above, resolved by name |
| `GAMEID` | `umu-<app-name>` | per-app fixes; an anti-cheat title wants its real id from umu's database |
| `PROTON_VERB` | `run` | — |

To install an app rather than run a portable one, point the first run at the
installer and the second at what the installer produced, under the same app
name — giving a different executable re-registers it:

```bash
winapp mysol ~/Downloads/setup.exe              # installs
winapp mysol 'C:\Program Files\MySol\sol.exe'  # re-registers, runs
winapp mysol                                    # from then on
```

When the executable being registered looks like an installer (`setup`,
`install`, `update`, `unins`) and its prefix is brand new, `winapp` says how to
hand over instead of leaving you to re-run the installer by accident:

```
winapp: mysol -> /home/sral/Downloads/setup.exe
winapp: that looks like an installer; once it finishes, point mysol at what it installed:
  winapp --set mysol 'C:\Program Files\...\app.exe'
```

**Worth knowing:**

- **First launch of a new app name takes about a minute** while the prefix is
  built. Everything after that is immediate. A half-built prefix is left in
  place if the first run fails: `winapp --forget <app-name>` drops the
  registration and `rm -rf ~/Games/<app-name>` starts over from nothing.
- **DPI is matched to the focused monitor.** `envs.lua` sets
  `xwayland:force_zero_scaling`, so wine windows are not scaled by the
  compositor and wine has to be told its DPI via `LogPixels` — which it reads
  once at startup. `winapp` writes the focused monitor's scale into the prefix
  before launching, skipping the write while a `wineserver` for that prefix is
  alive (it would be ignored, and rewritten on exit). Same reasoning as
  `omarchy-launch-battlenet`. Both readings were seen: `eDP-1` at scale 1.25 →
  `LogPixels` `0x78` (120 dpi), external `DP-3` at scale 1 → `0x60` (96 dpi).
  So the value follows whichever monitor is focused at launch, and the
  **first** run of a brand-new prefix stays at 96 dpi because there is no
  `user.reg` to write yet.
- **`--` separation for odd cases.** A second word that is an existing path (or
  a `C:\` path) is taken as a new executable; a word starting with `-` is
  always an argument for the app, so `winapp sol -windowed` cannot be mistaken
  for a file.
- **`~/Games/mi2` and `~/Games/IndianaJonesFateOfAtlantis` are not Windows
  apps** — they are ScummVM game data (`Atlantis` has no `.EXE` at all).
  `MONKEY2.EXE` is a DOS binary: Proton will launch it and it will still want
  DOSBox.
- **Checked end to end**, not just assumed: `sol.exe` from
  `~/Games/MS_Solitaire_Windows_XP` opened a "Solitaire" window under
  GE-Proton, with umu reporting `GE-Proton is up to date` and `steamrt4 is up
  to date` (so nothing was downloaded) — once with the path given, and then
  again as plain `winapp solitaire`, which read the executable out of the
  registry and opened the same window. Throwaway prefixes were removed
  afterwards.

A launcher entry is the same thing as the existing ones — copy
`~/.local/share/applications/battlenet.desktop` and point `Exec=` at
`winapp <app-name>` (the name is enough once it is registered).

### Fan control

A ThinkPad-specific tool that takes manual control of the fan from the keyboard,
while keeping a temperature floor. It is not `fancontrol` from lm_sensors; that
one is still at `/usr/bin/fancontrol`, and its disabled unit uses
`/usr/sbin/fancontrol`.

```bash
fancontrol up      # one level up; from auto, take manual control at maximum
fancontrol down    # one level down; at the floor, write auto
fancontrol auto    # hand the fan back to the embedded controller
fancontrol status  # temperature, level, RPM, guard state
```

| Key | Action |
|---|---|
| `SUPER + CTRL + ALT + EQUAL` | Fan faster |
| `SUPER + CTRL + ALT + MINUS` | Fan slower |
| `SUPER + CTRL + ALT + 0` | Fan auto |

Every simpler `SUPER + <modifier> + EQUAL/MINUS` combination is already
Omarchy's window resize (`SUPER + MINUS` etc.). `SUPER + CTRL + ALT +
EQUAL/MINUS/0` was free, symmetric, and the `=`/`-` keys are the `+`/`-` pair
without forcing a fourth modifier. Checked with
`omarchy menu keybindings --print` before binding them.

**How it behaves.** Firmware levels are 1–7; `0` (fan stopped) and `full-speed`
(disengaged) are deliberately not exposed. `auto` is the firmware's own curve.
The manual floor comes from the hottest of the `coretemp`, `thinkpad`, `acpitz`
and `nvme` hwmon temperature inputs:

| Hottest sensor | Manual floor |
|---|---|
| < 50 °C | 1 |
| 50–59 °C | 2 |
| 60–67 °C | 3 |
| 68–72 °C | 4 |
| 73–76 °C | 5 |
| 77–79 °C | 6 |
| ≥ 80 °C | 7 |

An NVMe-only reading is not enough: at least one CPU/board sensor must be
readable, otherwise manual control is refused rather than run blind.

- `up` from `auto`: level 7. The EC does not expose its current auto level, so
  only 7 is guaranteed not to be a *decrease*. From a manual level, `up` is one
  step, clamped to the floor and to 7.
- `down` from `auto`: the floor for the current temperature (the quietest safe
  manual level). If the fan is already stopped, it stays auto. From a manual
  level, `down` is one step; if that would go below the floor, it writes `auto`.
  So `-` at the floor always gives the EC back the fan.
- `auto` writes `level auto` and disables the kernel watchdog.
- At ≥95 °C every command (and the guard) forces `auto`, letting the EC take
  over rather than trusting a manual level.

**The guard.** `fancontrol-guard.service` is a root systemd service started on
demand by `fancontrol-root`. Every 5 s it reads the same sensors; it raises the
level if it is below the floor, re-arms the kernel fan watchdog (30 s) on every
manual tick, and at ≥95 °C writes `auto`. When the fan has been in auto for 30 s
it exits, so there is no permanent daemon while idle. If the guard dies, the kernel's own
fan watchdog returns the fan to auto within 30 s. `journalctl -u fancontrol-guard`
has the raises.

**What runs as root, and why.** `/proc/acpi/ibm/fan` is root-owned and
`fan_control` is off by default. `install.sh` (with a sudo prompt; never run
`./install.sh` itself with sudo) installs:

| Path | Why |
|---|---|
| `/usr/local/bin/fancontrol` | The user-facing CLI, as a root-owned copy, so `sudo fancontrol` can never execute a user-writable file. |
| `/usr/local/lib/oma-malleations/fancontrol-root` | The only program that writes the fan. The sudoers rule lets it run only `up`, `down` and `auto`; it writes only `level 1..7`, `level auto` and `watchdog <n>`. |
| `/etc/systemd/system/fancontrol-guard.service` | The 5 s temperature guard, started on demand. |
| `/etc/modprobe.d/oma-malleations-fancontrol.conf` | `options thinkpad_acpi fan_control=1`; the driver disables manual fan control by default. |
| `/etc/sudoers.d/oma-malleations-fancontrol` | NOPASSWD for exactly the three helper subcommands, so the keybinding never prompts. |

The sudoers rule names the root-owned helper path, never the repo; the helper is
copied, not symlinked. The installed CLI also ignores `FANCONTROL_HELPER` when
run as root. Re-running `./install.sh` is idempotent.

**Enabling it.** `install.sh` writes the modprobe option, **rebuilds the
initramfs**, and, when run in a terminal, offers to reload `thinkpad_acpi`
immediately so the fan works before the next reboot.

A reboot alone is not enough on this machine. The Omarchy preset builds with
`-S autodetect`, so the initramfs carries every module and udev starts
`thinkpad_acpi` from *inside* the initramfs: its `thinkpad_acpi:` lines land
about 2 ms after `Run /init as init process`, well before the root filesystem
is unlocked. The `modconf` hook copies `/etc/modprobe.d/*.conf` into that
initramfs as a snapshot, so a newly written option only reaches the driver if
the initramfs is regenerated afterwards. If a reboot brings back
`fan_control=N`, rebuild it and reboot again:

```bash
sudo limine-mkinitcpio     # or: sudo mkinitcpio -P
```

Without a reboot (works until the next boot, which is why the initramfs matters):

```bash
sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi
```

While `fan_control=N`, `fancontrol status` shows `fan_control=N` and `up`/`down`
answer with a notification explaining the fix. `fancontrol --dry-run up` shows
the writes without touching anything.

**Name collision.** `/usr/local/bin` is ahead of `/usr/bin`, so `fancontrol`
means this tool. The lm_sensors tool is still `/usr/bin/fancontrol` (and
`/usr/sbin/fancontrol`, which its disabled unit uses). If a script expects that
one, call it by absolute path; if a shell cached the old path, `hash -r`. The
keybindings and menu rows pin `/usr/local/bin/fancontrol` so a missing install
cannot fall through to the lm_sensors tool.

**Why the curve looks like that.** The X1 Carbon Gen 9 reference
`luisgerhorst/fancontrol-tpx1c9` maps PWM 35 ≈ 4500 RPM and 255 ≈ 8000 RPM, and
its quiet curve is much lower than the EC's aggressive auto at 48 °C (≈ 5500 RPM
here). The table above is a manual *floor*, not a target: it lets `-` get below
auto at normal temperatures, while the guard raises the level if the temperature
actually climbs. The kernel watchdog is the backstop.

### Sleep lock (temporary)

`omarchy-sleep-lock.service` is what locks the screen before suspend. Here it was
restart-looping every ~2 seconds — 22,821 times in ~12h, with the machine not
sleeping at all — and lock-before-suspend silently never ran.

Cause: `omarchy-system-sleep-monitor` calls `dbus-monitor --system` by bare name.
Conda is prepended to `PATH` in `~/.bashrc` even for non-interactive shells, and
that `PATH` reaches the systemd user manager, so the name resolves to conda's
`dbus-monitor`. That copy is built with its own prefix, so the system bus becomes
`~/opt/miniconda3/var/run/dbus/system_bus_socket`:

```
Failed to open connection to system bus: Failed to connect to socket
/home/sral/opt/miniconda3/var/run/dbus/system_bus_socket: No such file or directory
```

The monitor died before `systemd-inhibit` was ever established, so there was no
delay inhibitor and no lock. Nothing surfaced it: the unit was "restarting", not
"failed", and systemd's start rate limit never engaged.

The drop-in pins a system-only `PATH` for that one unit, which holds no matter
what the session imports into the manager environment:

```bash
systemctl --user show omarchy-sleep-lock.service -p Environment -p NRestarts
systemd-inhibit --list | grep Omarchy   # expect the "Lock screen before suspend" row
```

**Delete it when the Omarchy fix lands.** [Issue #19331](https://github.com/omacom/omarchy/issues/19331)
asks for `/usr/bin/dbus-monitor` by absolute path. Once that ships: drop
`config/systemd/user/` from this repo, `rm -rf ~/.config/systemd/user/omarchy-sleep-lock.service.d`,
then `systemctl --user daemon-reload && systemctl --user restart omarchy-sleep-lock.service`
and confirm the inhibitor is still listed.

### Bluetooth after hibernation

A hibernate resume leaves this machine's Intel AX201 (`8087:0026`, usb 3-10)
with the USB device re-enumerated but the controller no longer answering HCI
commands. BlueZ then still reports the adapter as `Powered: yes`, so nothing on
the desktop side can tell, and the Bluetooth switch in the bar does nothing when
clicked:

- `omarchy-bluetooth-power on` starts with `rfkill unblock bluetooth`, a no-op on
a radio that is already unblocked — it never re-probes the USB device;
- its fallback, `bluetoothctl power on`, fails against a wedged chip and sends
its output to `/dev/null`, so the switch just snaps back;
- `omarchy-restart-bluetooth` (menu: *Update → Hardware → Bluetooth*) does not
restart anything in Omarchy 4.5.0-3: it is a 7-line script that runs
`rfkill unblock bluetooth` and `rfkill list bluetooth`. Also a no-op here.

Evidence from 2026-12-03, after the 21:03:39 hibernate resume and eight useless
clicks (`unblock` every time, never a `block`), then the recovery at 21:12:49:

```
Bluetooth: hci0: Opcode 0x0c1a failed: -110              (HCI command timeout)
Bluetooth: hci0: Error when powering off device on rfkill (-110)
Bluetooth: hci0: Failed usb_autopm_get_interface: -16    (EBUSY)
Bluetooth: hci0: Firmware loaded in 2135810 usecs        (after block + unblock)
```

What recovers it by hand is a real down/up cycle of the radio, which drops and
re-probes the USB device and reloads its firmware:

```bash
omarchy-bluetooth-power off && omarchy-bluetooth-power on
```

The hook does that automatically, on `hibernate` only, and only when the
controller is actually broken — `Powered: yes` is a BlueZ cache, so it starts
discovery as a real hardware probe and leaves a working adapter alone. A radio
the user soft-blocked is left off. Every line carries the run's context, so two
hibernate resumes in a row cannot be read as one:

```bash
journalctl -t oma-malleations-bluetooth -b
# hibernate resume: adapter answered; nothing to do
# hibernate resume: adapter did not come up with the resume; resetting the radio
# hibernate resume: adapter back
# hibernate resume: bluetooth is switched off (soft-blocked); leaving it alone
```

The PID in brackets is the run boundary; the hook writes at most two lines per
resume and nothing outside `post`/`hibernate`.

Test it without hibernating — power the adapter down (not blocked) and run the
hook as systemd-sleep would:

```bash
bluetoothctl power off
sudo /usr/lib/systemd/system-sleep/90-oma-malleations-bluetooth-reset post hibernate
bluetoothctl show | grep Powered   # Powered: yes
```

A wedged controller must never fail a sleep cycle, so the hook always exits 0.

### FluxFM usage

```bash
fluxfm                  # FluxFM Berlin 24/7
fluxfm 80s              # any channel, see: fluxfm --list
fluxfm --sync-playlist  # rewrite the all-channels playlist for the cliamp TUI
```

- Player already running → the station is switched over cliamp's IPC socket, no
  new window, the Omarchy audio panel (MPRIS) updates in place.
- Player not running → cliamp opens in a terminal on that station, using
  Omarchy's TUI app-id (`cliamp`) so it behaves like `SUPER + SHIFT + ALT + M`.
- A fresh launch always passes `--low-power`. The stock visualizer repaints the
  whole TUI at 20 fps and runs an FFT over every audio buffer: measured 12% of
  one core with a 320 kbps stream, versus 0.8% idle. Only a launch can set the
  flag, so a player that is already running keeps its mode — the live equivalent
  is the TUI's settings row *visualizer → "Disable the visualizer to save CPU"*
  (or `cliamp vis <mode>` for a cheaper animation).
- Streaming URLs are the direct 320 kbps MP3s, verified against
  `fluxfm.streamabc.net` (unknown slugs silently fall back to Berlin, so each
  slug was checked by its resolved stream id, not by HTTP 200).

## Windows VM (`projects/windows-vm/`)

Tracked here so the work has a history, but **not** a malleation: nothing is
symlinked, `install.sh` ignores `projects/`, and it needs docker (root) to run.
The VM itself is the one `omarchy-windows-vm` installed — same disk, same MAC,
same SMBIOS serial — restarted with a fixed CPU model, a fixed SMBIOS UUID and
Secure Boot + a vTPM 2.0, so Windows sees the same machine on every boot and
(ideally) on every host.

```bash
cd ~/Develop/oma-malleations/projects/windows-vm
./vm.sh launch      # up + RDP, auto-stop on close      ./vm.sh verify
./vm.sh up|down|status|console|guest-info|rdp
```

The guest password is **not** in the repo: `docker-compose.yml` interpolates
`$WINDOWS_PASSWORD` and the real value lives in a gitignored `.env` next to it
(`chmod 600`). Copy the directory to another machine and recreate `.env` there.

`README.md` in that directory is the full story: why the CPU reports an i7‑8700,
what `windows_secure` does, activation notes, and the alternative for a **Windows
11 Home** guest (libvirt + virt-manager + SPICE, no docker) if the existing
unactivated Pro guest ever needs to become a personalised desktop.
`TODO.md` holds the open decision — keep Pro unactivated versus build the Home VM
versus buy a retail Pro key.

## Install

```bash
cd ~/Develop/oma-malleations
./install.sh --dry-run   # see what it would touch
./install.sh             # link, install fan root bits, reload menu + Hyprland + tmux
./install.sh --user-only # skip the root-owned fan-control pieces
./install.sh status      # what is linked, what backups and root bits exist
```

Run it as your user, not with `sudo`; it asks for sudo itself when installing
the root-owned fan-control pieces.

Real files in the way are moved to
`~/.local/state/oma-malleations/backups/<timestamp>/`, so a first install
preserves whatever you had in `omarchy-menu.jsonc` or `bindings.lua` — and the
symlink that used to be `~/.config/tmux/tmux.conf`. Nothing is deleted.

After linking and installing the fan-control pieces (unless `--user-only`),
`install.sh` reloads the menu, runs `hyprctl reload` and prints `hyprctl
configerrors` if Hyprland complained about the bindings, then sources the tmux
config into the running server. It also rebuilds the initramfs (so
`fan_control=1` is in the image the boot loader starts) and offers to reload
`thinkpad_acpi`, so the option takes effect without a reboot at all; see [Fan
control](#fan-control).

A **symlink** in the way is moved aside and never written through, so installing
from this repo can't modify a file that belongs to another checkout — and neither
can an `omarchy refresh` that copies over it, since the live path is a real file
again. The tmux config is the case this was built for; see [tmux](#tmux) for what
that symlink was and where it went.

## How to keep track of customizations (what people actually do)

The core problem: Omarchy ships defaults in `/usr/share/omarchy/` (owned by the
package, replaced on update) and your overrides in `~/.config/` (yours). Only
track the second kind.

Three common patterns:

1. **Symlink farm** (what this repo does, except the root-owned fan bits). Repo
   layout mirrors `$HOME`; a small installer links each file into place. Edits
   in `~/.config/` are edits in the repo — `git status` always shows the truth,
   no copy step to forget.
2. **`stow` / `chezmoi` / `yadm`.** Same idea, a mature tool on top: stow gives
   you per-package symlink trees, chezmoi adds templating and per-machine
   differences (`{{ .chezmoi.hostname }}`), yadm is "git on `$HOME`" with
   encryption. Worth switching to if this repo grows past one machine.
3. **Copy + install script** (no symlinks). Simple, but you must remember to copy
   back after editing — people drift. My old `~/Develop/dotfiles` is this style.

Omarchy-specific notes that matter more than the tooling:

- **Sanctioned extension points** — they survive updates by design:
  `~/.config/omarchy/extensions/omarchy-menu.jsonc` (menu rows),
  `~/.config/omarchy/hooks/<event>.d/` (automation hooks),
  `~/.config/hypr/bindings.lua` (`o.bind` / `o.rebind`),
  `~/.config/omarchy/themes/<name>/` (custom themes),
  `~/.config/omarchy/plugins/` (cloned shell plugins).
  Prefer these over hand-editing a stock config file.
- **`omarchy refresh <component>`** resets a config to defaults and backs up your
  version first — recover from a bad edit rather than by re-reading the defaults.
- **Migrations and updates** touch `/usr/share/omarchy/` and `~/.local/state/`,
  not your `~/.config/` files; the real risk is *stock* config gaining new
  options, which a wholesale copied file hides. Another reason to keep tracked
  files small and specific (this repo overrides only the menu extension, and for
  tmux keeps a delta snippet that the stock file sources).
- **A stock config with no extension point** (tmux, btop) doesn't need a
  wholesale copy: keep the shipped file and have it `source`/`include` a tracked
  snippet. You lose nothing on update and still get the change. `install.sh`'s
  `layer` does that for tmux.
- Committing the `/usr/share/omarchy/` file you edited "for reference" is the
  one anti-pattern: it will look authoritative later and be wrong.

## Adding a new malleation

1. Put the file in the repo under `config/...` or `bin/...` (mirror the real
   path). A root-owned file goes under `system/...` instead.
2. Add a `link` line in `install.sh` — or a `layer` line, if the file is a
   snippet that a stock config should `source` instead of replacing it. A
   `system/...` file gets an `install` line (a root-owned copy, never a symlink,
   so a user-writable repo can never become root code).
3. `./install.sh`, commit.

Not everything worth tracking is a malleation. Work that installs nothing into
`~/.config/` (a fork of an Omarchy script, a VM definition, notes) goes under
`projects/<name>/` with its own README instead — `install.sh` never looks there,
so nothing in `projects/` can affect a fresh `omarchy update`.

Verified sources used while building this:

- `omarchy menu --help`, `/usr/share/omarchy/shell/plugins/menu/Menu.qml`
  (`action` rows run through `bash -lc`, dotted ids imply parent submenus).
- `/proc/acpi/ibm/fan` (`status`, `speed`, `level`), the hwmon `coretemp`,
  `thinkpad`, `acpitz` and `nvme` temperature inputs, and
  `/sys/module/thinkpad_acpi/parameters/fan_control`.
- The kernel `thinkpad-acpi` documentation, fan section: `fan_control=1` is off
  by default, levels are 0–7 plus `auto`/`full-speed`, and the driver's fan
  safety watchdog reverts to a safe setting if userspace stops refreshing it
  (configurable up to 120 s; this tool uses 30 s).
- `omarchy osd` and `/usr/share/omarchy/shell/plugins/osd/OsdModel.js`
  (`iconFor` passes an unknown icon name through as a glyph; `-i` with U+F0210
  `md-fan` is the fan icon).
- `omarchy menu keybindings --print` for the free `SUPER + CTRL + ALT +
  EQUAL/MINUS/0` pair; every simpler `SUPER + <modifier> + EQUAL/MINUS` is a
  window-resize binding.
- `luisgerhorst/fancontrol-tpx1c9` (X1 Carbon Gen 9) for the PWM/RPM sanity
  check: PWM 35 ≈ 4500 RPM, 255 ≈ 8000 RPM. The tool here uses firmware levels,
  not PWM; the reference only informs the conservative floor.
- `/usr/share/omarchy/default/hypr/bindings/applications.lua` (cliamp is
  preinstalled and bound to `SUPER + SHIFT + ALT + M`).
- `cliamp --help`, `cliamp open --help` (`cliamp://play?url=…` plays over IPC or
  starts the player), `cliamp playlist create` (playlist TOML format).
- `omarchy-menu-input` / `omarchy-menu-select` (the menu's `input` and `select`
  modes, `--width`, and the `<glyph><TAB><label>` option form that returns only
  the label), `Menu.qml` `applyDmenuSelection` (Enter closes the box with the
  typed text, no matching row needed).
- `/usr/share/omarchy/shell/Commons/Util.qml` (`execDetached` is `bash -lc`;
  the comment there on keeping input out of a shell is why `omarun` splits argv
  itself), `/usr/share/omarchy/default/hypr/helpers.lua` (`{ launch = … }` wraps
  with `uwsm-app --`, so a plain `o.bind` string stays unwrapped).
- `uwsm-app --help` (accepts an executable name or path, blocks until the app
  exits — hence `setsid --fork`), `/usr/share/applications/*.desktop`
  `Terminal=true` (btop, cliamp, nvim: the terminal-app test),
  `omarchy-launch-tui`, `omarchy-notification-send`.
- `omarchy-refresh-tmux` (`omarchy-refresh-config tmux/tmux.conf`), whose `cp -f`
  **follows a symlink and writes through it** — that is why `layer` moves a
  symlink aside before copying, and why the tmux delta is a snippet, not a
  tracked copy of the whole file. `omarchy-restart-tmux` only sources the config
  into a running server (no `kill-server`), so applying it is safe mid-session.
  `omarchy-menu-tmux-keybindings` sources the config into a throwaway server with
  every table unbound first, so the `?` popup reflects the snippet exactly —
  stale bindings included, which is why the replaced `C-Space` row is unbound.
  `tmux show-options -g prefix2` prints `None` when unset (stock sets `C-b`).
- `man 8 systemd-sleep` (hooks run as `pre`/`post` with the sleep verb as `$2`,
  from `/usr/lib/systemd/system-sleep/`, as root, with a bare `PATH`), and
  `/usr/share/omarchy/bin/omarchy-bluetooth-power` — the soft block is the state,
  `unblock` alone never re-probes the USB device, and its `bluetoothctl power on`
  fallback discards its own error output.
- `journalctl -b` around the 2026-12-03 21:03:39 resume from S4 (kernel HCI
  timeouts, `usb 3-10` re-enumeration, firmware reload) and `bluetoothctl show`
  `PowerState: off-blocked` versus BlueZ's cached `Powered:` value, which is why
  the hook probes discovery rather than trusting the property.
