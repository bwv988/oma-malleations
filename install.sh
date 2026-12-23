#!/usr/bin/env bash
# install.sh - link oma-malleations into the live system
#
#   ./install.sh            link everything, install the fan-control root bits,
#                           reload the menu, Hyprland and tmux
#   ./install.sh --dry-run  show what would happen
#   ./install.sh --user-only
#                           skip the root-owned fan-control pieces
#   ./install.sh status     show link state
#
# Repo layout mirrors the home directory:
#   config/<path>  ->  ~/.config/<path>
#   bin/<name>     ->  ~/.local/bin/<name>
# Root-owned files live under system/ and are copied, never symlinked, because
# a sudoers rule must not point at a file the user can edit.
#
# Real files that are in the way are moved to
#   ~/.local/state/oma-malleations/backups/<timestamp>/
# so nothing is ever lost. Re-running is safe. A symlink in the way is moved
# too, never written through, so no other repo's file is ever modified.

set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
state="${XDG_STATE_HOME:-$HOME/.local/state}/oma-malleations"
backup="$state/backups/$(date +%Y%m%d-%H%M%S)"
dry_run=0
user_only=0
fan_system_ok=1
mode=install

while (($#)); do
  case $1 in
    --dry-run | -n) dry_run=1 ;;
    --user-only) user_only=1 ;;
    status | --status) mode=status ;;
    -h | --help)
      sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'install.sh: unknown argument %q\n' "$1" >&2
      exit 2
      ;;
  esac
  shift
done

if ((EUID == 0)); then
  printf 'install.sh: run as your user, not with sudo; it asks for sudo when needed.\n' >&2
  exit 1
fi

run() {
  if ((dry_run)); then
    printf 'would: %s\n' "$*"
  else
    "$@"
  fi
}

sudo_run() {
  if ((dry_run)); then
    printf 'would: sudo %s\n' "$*"
  else
    sudo "$@"
  fi
}

# Hardware detection: some pieces are only correct on specific machines.
is_thinkpad() {
  local family name
  family=$(cat /sys/class/dmi/id/product_family 2>/dev/null || true)
  name=$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)
  case "$family $name" in
    *ThinkPad*) return 0 ;;
    *) return 1 ;;
  esac
}

has_intel_ax201_bluetooth() {
  local modalias
  for modalias in /sys/class/bluetooth/hci*/device/modalias; do
    [[ -f $modalias ]] || continue
    if grep -iqE 'usb:v8087p0026' "$modalias" 2>/dev/null; then
      return 0
    fi
  done
  return 1
}

# stash <destination>: move a real file or symlink into this run's backup dir.
stash() {
  local dest=$1 rel
  rel=${dest#"$HOME"/}
  run mkdir -p "$backup/$(dirname "$rel")"
  run mv "$dest" "$backup/$rel"
  printf 'backup  %s -> %s\n' "$dest" "$backup/$rel"
}

# link <target-in-repo> <destination>
link() {
  local src="$repo/$1" dest="$2" current

  if [[ ! -e $src ]]; then
    printf 'missing in repo: %s\n' "$1" >&2
    return 1
  fi

  if [[ -L $dest ]]; then
    current=$(readlink -f "$dest")
    if [[ $current == "$(readlink -f "$src")" ]]; then
      printf 'linked  %s\n' "$dest"
      return 0
    fi
  fi

  if [[ -e $dest || -L $dest ]]; then
    stash "$dest"
  fi

  run mkdir -p "$(dirname "$dest")"
  run ln -sfn "$src" "$dest"
  printf 'new     %s -> %s\n' "$dest" "$src"
}

# layer <config-path> <include-line>
#
# Keep ~/.config/<config-path> as the shipped Omarchy default and have it end by
# sourcing <include-line> — the pattern for a config whose deltas are recorded
# in this repo instead of replacing the whole stock file. A symlink standing in
# the way is stashed and replaced by the default, so the snippet becomes the only
# source of the deltas; an existing real file is left alone, only appended to.
layer() {
  local rel=$1 include=$2 dest="$HOME/.config/$1"
  local stock="${OMARCHY_PATH:-/usr/share/omarchy}/config/$1"

  if [[ ! -f $stock ]]; then
    printf 'not a shipped config on this system: %s\n' "$rel" >&2
    return 1
  fi

  if [[ -L $dest ]]; then
    stash "$dest"
    run mkdir -p "$(dirname "$dest")"
    run cp "$stock" "$dest"
    printf 'default %s (replaced the symlink with the Omarchy default)\n' "$dest"
  elif [[ ! -e $dest ]]; then
    run mkdir -p "$(dirname "$dest")"
    run cp "$stock" "$dest"
    printf 'default %s\n' "$dest"
  fi

  if grep -qxF -- "$include" "$dest" 2>/dev/null; then
    printf 'sources %s\n' "$include"
    return 0
  fi

  if ((dry_run)); then
    printf 'would: append "%s" to %s\n' "$include" "$dest"
  else
    printf '\n%s\n' "$include" >>"$dest"
    printf 'append  %s (one line, sources the snippet)\n' "$dest"
  fi
}

# show_installed <repo-file> <installed-path>
show_installed() {
  local src=$1 dest=$2
  if [[ -L $dest ]]; then
    printf '%-52s (symlink, not a root-owned copy)\n' "$dest"
  elif [[ ! -e $dest ]]; then
    printf '%-52s (missing)\n' "$dest"
  elif cmp -s "$src" "$dest"; then
    printf '%-52s (installed, up to date)\n' "$dest"
  else
    printf '%-52s (installed, differs from repo)\n' "$dest"
  fi
}

# rebuild_initramfs: bake /etc/modprobe.d into the initramfs.
#
# A reboot alone does not pick up a new `options thinkpad_acpi ...` line on this
# system: the preset builds with `-S autodetect`, so the initramfs carries every
# module and udev starts thinkpad_acpi from inside it (a few ms after /init,
# before the root filesystem is unlocked). The initramfs also carries its own
# snapshot of /etc/modprobe.d, taken at build time, so the option only exists at
# boot if the initramfs is rebuilt after the file is written.
rebuild_initramfs() {
  local cmd
  if command -v limine-mkinitcpio >/dev/null 2>&1; then
    cmd=(limine-mkinitcpio)
  elif command -v mkinitcpio >/dev/null 2>&1; then
    cmd=(mkinitcpio -P)
  else
    printf 'could not find mkinitcpio; rebuild the initramfs by hand so that\n' >&2
    printf 'fan_control=1 is inside it, then reboot.\n' >&2
    return 1
  fi
  printf '\nthinkpad_acpi starts from the initramfs, so the option has to be in it.\n'
  printf 'Rebuilding the initramfs (%s) ...\n' "${cmd[*]}"
  sudo_run "${cmd[@]}" || {
    printf 'initramfs rebuild failed; fan_control=1 will not apply at boot\n' >&2
    return 1
  }
}

# The fan-control pieces that must be root-owned. The user-facing command is a
# copy, not a symlink, so `sudo fancontrol` can never execute user-writable code.
install_fancontrol_system() {
  local template tmp sudoers_tmp fan_control reply
  printf '\nfancontrol: installing the root-owned pieces\n'

  if ! command -v sudo >/dev/null 2>&1; then
    printf 'sudo is not available; fan control needs these files installed as root:\n' >&2
    printf '  /usr/local/bin/fancontrol\n' >&2
    printf '  /usr/local/lib/oma-malleations/fancontrol-root\n' >&2
    printf '  /etc/systemd/system/fancontrol-guard.service\n' >&2
    printf '  /etc/modprobe.d/oma-malleations-fancontrol.conf\n' >&2
    printf '  /etc/sudoers.d/oma-malleations-fancontrol\n' >&2
    return 1
  fi

  sudo_run install -Dm0755 "$repo/bin/fancontrol" /usr/local/bin/fancontrol
  sudo_run install -Dm0755 "$repo/bin/fancontrol-root" \
    /usr/local/lib/oma-malleations/fancontrol-root
  sudo_run install -Dm0644 "$repo/system/systemd/fancontrol-guard.service" \
    /etc/systemd/system/fancontrol-guard.service
  sudo_run install -Dm0644 "$repo/system/modprobe.d/oma-malleations-fancontrol.conf" \
    /etc/modprobe.d/oma-malleations-fancontrol.conf

  template="$repo/system/sudoers.d/oma-malleations-fancontrol.in"
  sudoers_tmp=/etc/sudoers.d/.oma-malleations-fancontrol.new
  tmp=$(mktemp)
  sed "s|@USER@|$(id -un)|g" "$template" >"$tmp"
  if ((dry_run)); then
    printf 'would: install -Dm0440 <rendered %s> /etc/sudoers.d/oma-malleations-fancontrol\n' \
      "$(basename "$template")"
    sed 's/^/    /' "$tmp"
  else
    if ! sudo install -Dm0440 "$tmp" "$sudoers_tmp"; then
      rm -f "$tmp"
      printf 'could not stage the sudoers file\n' >&2
      return 1
    fi
    if ! sudo visudo -cf "$sudoers_tmp" >/dev/null; then
      sudo rm -f "$sudoers_tmp"
      rm -f "$tmp"
      printf 'generated sudoers file failed visudo validation; not installing\n' >&2
      return 1
    fi
    sudo mv "$sudoers_tmp" /etc/sudoers.d/oma-malleations-fancontrol
    sudo chmod 0440 /etc/sudoers.d/oma-malleations-fancontrol
  fi
  rm -f "$tmp"

  sudo_run systemctl daemon-reload
  if systemctl is-active --quiet fancontrol-guard.service 2>/dev/null; then
    sudo_run systemctl restart fancontrol-guard.service
  fi

  fan_control=missing
  if [[ -r /sys/module/thinkpad_acpi/parameters/fan_control ]]; then
    fan_control=$(</sys/module/thinkpad_acpi/parameters/fan_control)
  fi

  if [[ $fan_control != Y ]]; then
    printf '\nthinkpad_acpi is loaded with fan_control=%s.\n' "$fan_control"
    rebuild_initramfs || true
    if ((dry_run)); then
      printf '\nThe module option would be inside the rebuilt initramfs; it would take\n'
      printf 'effect after a reboot, or now with:\n'
    else
      printf '\nThe module option is inside the initramfs now, so it takes effect after a\n'
      printf 'reboot. Until then, the running module can be reloaded by hand with:\n'
    fi
    printf '  sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi\n'
    if ((dry_run)); then
      printf 'would: ask to reload thinkpad_acpi now\n'
    elif [[ -t 0 ]]; then
      printf '\nReload thinkpad_acpi now to enable fan control? [y/N] '
      read -r reply || reply=
      case $reply in
        [Yy]*)
          if sudo modprobe -r thinkpad_acpi && sudo modprobe thinkpad_acpi; then
            if [[ -r /sys/module/thinkpad_acpi/parameters/fan_control ]]; then
              fan_control=$(</sys/module/thinkpad_acpi/parameters/fan_control)
            fi
            if [[ $fan_control == Y ]]; then
              printf 'reloaded thinkpad_acpi; fan_control=1 (the initramfs keeps it after a reboot)\n'
            else
              printf 'reloaded, but fan_control is still %s; reboot instead\n' "$fan_control" >&2
            fi
          else
            printf 'reload failed; reboot instead\n' >&2
          fi
          ;;
      esac
    fi
  else
    printf 'thinkpad_acpi fan_control is enabled\n'
  fi
}

# The hibernate-resume Bluetooth reset. Root-owned because systemd-sleep runs
# every /usr/lib/systemd/system-sleep/ hook as root; the repo file is only a
# template that is copied, never linked (a user-writable file must not be able
# to become root code at resume time).
install_bluetooth_resume_system() {
  local hook=90-oma-malleations-bluetooth-reset
  printf '\nbluetooth: installing the hibernate-resume hook\n'
  sudo_run install -Dm0755 "$repo/system/systemd/system-sleep/$hook" \
    "/usr/lib/systemd/system-sleep/$hook"
}

show_status() {
  local dest fan_control tmux_conf
  for dest in "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc" \
    "$HOME/.local/bin/fluxfm" \
    "$HOME/.local/bin/omarun" \
    "$HOME/.local/bin/winapp" \
    "$HOME/.config/hypr/bindings.lua" \
    "$HOME/.config/tmux/oma-malleations.conf" \
    "$HOME/.config/systemd/user/omarchy-sleep-lock.service.d/10-conda-path.conf"; do
    if [[ -L $dest ]]; then
      printf '%-52s -> %s\n' "$dest" "$(readlink "$dest")"
    elif [[ -e $dest ]]; then
      printf '%-52s (real file, not linked)\n' "$dest"
    else
      printf '%-52s (missing)\n' "$dest"
    fi
  done

  tmux_conf="$HOME/.config/tmux/tmux.conf"
  if [[ -L $tmux_conf ]]; then
    printf '%-52s (symlink to another repo: %s)\n' "$tmux_conf" "$(readlink "$tmux_conf")"
  elif grep -qxF -- "source-file ~/.config/tmux/oma-malleations.conf" "$tmux_conf" 2>/dev/null; then
    printf '%-52s (Omarchy default + oma-malleations.conf)\n' "$tmux_conf"
  elif [[ -e $tmux_conf ]]; then
    printf '%-52s (real file, does not source the snippet)\n' "$tmux_conf"
  else
    printf '%-52s (missing)\n' "$tmux_conf"
  fi

  printf '\nfancontrol (root-owned copies, not symlinks):\n'
  show_installed "$repo/bin/fancontrol" "/usr/local/bin/fancontrol"
  show_installed "$repo/bin/fancontrol-root" "/usr/local/lib/oma-malleations/fancontrol-root"
  show_installed "$repo/system/systemd/fancontrol-guard.service" "/etc/systemd/system/fancontrol-guard.service"
  show_installed "$repo/system/systemd/system-sleep/90-oma-malleations-bluetooth-reset" \
    "/usr/lib/systemd/system-sleep/90-oma-malleations-bluetooth-reset"
  show_installed "$repo/system/modprobe.d/oma-malleations-fancontrol.conf" "/etc/modprobe.d/oma-malleations-fancontrol.conf"
  if sudo -n -l 2>/dev/null | grep -q '/usr/local/lib/oma-malleations/fancontrol-root'; then
    printf '%-52s (NOPASSWD rule active)\n' "/etc/sudoers.d/oma-malleations-fancontrol"
  else
    printf '%-52s (not detected; inspect with "sudo -n -l")\n' "/etc/sudoers.d/oma-malleations-fancontrol"
  fi
  printf '%-52s %s\n' "fancontrol resolves to" "$(command -v fancontrol 2>/dev/null || printf 'not found')"
  if [[ -r /sys/module/thinkpad_acpi/parameters/fan_control ]]; then
    fan_control=$(</sys/module/thinkpad_acpi/parameters/fan_control)
    printf '%-52s fan_control=%s\n' "thinkpad_acpi" "$fan_control"
  else
    printf '%-52s (not loaded)\n' "thinkpad_acpi"
  fi
  printf '%-52s %s\n' "fancontrol-guard.service" "$(systemctl is-active fancontrol-guard.service 2>/dev/null || true)"

  if [[ -d ${state}/backups ]]; then
    printf '\nbackups in %s:\n' "$state/backups"
    ls -1 "$state/backups"
  fi
}

if [[ $mode == status ]]; then
  show_status
  exit 0
fi

link "config/omarchy/extensions/omarchy-menu.jsonc" \
  "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc"
link "bin/fluxfm" "$HOME/.local/bin/fluxfm"
link "bin/omarun" "$HOME/.local/bin/omarun"
link "bin/winapp" "$HOME/.local/bin/winapp"
link "config/hypr/bindings.lua" "$HOME/.config/hypr/bindings.lua"
# gestures: 4-finger swipe switches workspaces, macOS-style. The file is
# symlinked like the others, and hyprland.lua is made to require it last so
# it overrides the Omarchy defaults.
link "config/hypr/gestures.lua" "$HOME/.config/hypr/gestures.lua"
layer "hypr/hyprland.lua" 'require("hypr.gestures")'
# tmux: the snippet holds only the deltas, the stock file just sources it.
link "config/tmux/oma-malleations.conf" "$HOME/.config/tmux/oma-malleations.conf"
layer "tmux/tmux.conf" "source-file ~/.config/tmux/oma-malleations.conf"
# sleep-lock: the unit runs `dbus-monitor` by bare name, and conda's dbus tools
# come earlier on PATH; pin a system PATH for that unit. Temporary, until
# https://github.com/omacom/omarchy/issues/19331 is fixed.
link "config/systemd/user/omarchy-sleep-lock.service.d/10-conda-path.conf" \
  "$HOME/.config/systemd/user/omarchy-sleep-lock.service.d/10-conda-path.conf"

if ((user_only)); then
  fan_system_ok=0
  printf '\nskipping the root-owned fan-control pieces (--user-only)\n'
else
  if is_thinkpad; then
    install_fancontrol_system || {
      fan_system_ok=0
      printf '\nwarning: fan control is not fully installed; the keybindings will report the problem.\n' >&2
    }
  else
    fan_system_ok=0
    printf '\nfancontrol: skipping ThinkPad-specific fan control (not a ThinkPad)\n'
    printf 'The fan-control menu rows and keybindings will report a clean error if used.\n'
  fi

  if has_intel_ax201_bluetooth; then
    install_bluetooth_resume_system ||
      printf '\nwarning: the Bluetooth hibernate-resume hook is not installed; Bluetooth may\ncome back wedged and unmovable after a hibernate resume.\n' >&2
  else
    printf '\nbluetooth: skipping hibernate-resume hook (Intel AX201 8087:0026 not detected)\n'
  fi
fi

if ((!dry_run)); then
  chmod +x "$repo/bin/fluxfm" "$repo/bin/omarun" "$repo/bin/winapp" \
    "$repo/bin/fancontrol" "$repo/bin/fancontrol-root"
  # All-channels playlist, visible inside cliamp under Local Playlists.
  "$repo/bin/fluxfm" --sync-playlist
  # Re-read the JSONC extensions without restarting the bar.
  if command -v omarchy >/dev/null 2>&1; then
    omarchy menu refresh >/dev/null 2>&1 || \
      printf 'note: run "omarchy menu refresh" (or "omarchy restart shell") to reload the menu\n'
  fi
  # Keybindings are Lua: Hyprland reloads on save, then says what broke.
  if command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
    if hyprctl configerrors 2>&1 | grep -qv '^$'; then
      printf '\nHyprland config errors:\n'
      hyprctl configerrors
    fi
  fi
  # tmux: source the new config into the running server (no session is killed).
  if command -v omarchy-restart-tmux >/dev/null 2>&1; then
    omarchy-restart-tmux >/dev/null 2>&1 || true
  fi
  # sleep-lock: a user-unit drop-in only counts once the manager re-reads it.
  systemctl --user daemon-reload >/dev/null 2>&1 || true
  systemctl --user try-restart omarchy-sleep-lock.service >/dev/null 2>&1 || true
  if ((user_only)); then
    printf '\nDone (user files only).\n'
  elif ((!fan_system_ok)); then
    if is_thinkpad; then
      printf '\nDone. User files installed; fan control is not fully installed (see warnings above).\n'
    else
      printf '\nDone. User files installed; ThinkPad fan control skipped on this hardware.\n'
    fi
  else
    printf '\nDone. SUPER + R runs, SUPER + SHIFT + R runs again, tmux is on CTRL + A.\n'
    printf 'Fan: SUPER + CTRL + ALT + EQUAL faster, SUPER + CTRL + ALT + MINUS slower, SUPER + CTRL + ALT + 0 auto.\n'
  fi
fi
