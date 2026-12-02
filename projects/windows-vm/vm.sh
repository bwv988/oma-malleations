#!/usr/bin/env bash
# Pinned-CPU launcher for the omarchy Windows VM.
#
# Replaces `omarchy-windows-vm` for this VM: same disk, same MAC, same SMBIOS
# data, but a fixed CPU model and a fixed SMBIOS UUID instead of `-cpu host`
# (host passthrough) and a random per-boot UUID.
#
#   ./vm.sh launch [-k|--keep-alive]   start (if needed), connect over RDP,
#                                     stop afterwards unless --keep-alive
#   ./vm.sh up                         start only (no RDP)
#   ./vm.sh down                       graceful ACPI shutdown, remove container
#   ./vm.sh rdp                        connect to an already-running VM over RDP
#   ./vm.sh console                    open the web console in the browser
#   ./vm.sh status                     container state + CPU/UUID in use
#   ./vm.sh verify                     show -cpu/-uuid/-smbios, fail if not pinned
#   ./vm.sh guest-info                 last boot log lines (startup failures)
#
# Do NOT use `omarchy-windows-vm launch` any more: it starts the same data.img
# with `-cpu host`, which is a hardware change for Windows.
set -euo pipefail

DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="pinned-windows"
CONTAINER="windows-vm"
OTHER="omarchy-windows"          # container owned by omarchy-windows-vm
EXPECTED_CPU="Skylake-Client-v3"        # pinned feature set (portable, no AVX-512)
EXPECTED_MODEL="model=158"             # reported as 8th gen Core (Coffee Lake)
CREDENTIALS="$HOME/.config/windows/credentials"
KRB5_CONF="$HOME/.config/windows/krb5.conf"
WEB_URL="http://127.0.0.1:8006"

# --- docker access (may be gated behind sudo/polkit; no docker group needed) --

docker_needs_sudo() { ! docker info >/dev/null 2>&1; }

prime_sudo() {
  if docker_needs_sudo; then
    if sudo -n true 2>/dev/null; then
      return 0
    elif [[ -t 0 ]]; then
      sudo -v || { echo "sudo authentication failed." >&2; exit 1; }
    else
      echo "docker needs root here: run this from an interactive terminal." >&2
      exit 1
    fi
  fi
}

dk() {
  if docker_needs_sudo; then sudo docker "$@"; else docker "$@"; fi
}

compose() {
  local -a env_file=()
  # The guest password is not in the repo: docker-compose.yml interpolates
  # ${WINDOWS_PASSWORD}, the value lives in a gitignored .env next to it. Pass it
  # explicitly so it resolves the same however/wherever vm.sh is invoked.
  [[ -r $DIR/.env ]] && env_file=(--env-file "$DIR/.env")
  dk compose "${env_file[@]}" -p "$PROJECT" -f "$DIR/docker-compose.yml" "$@"
}

# --- helpers -----------------------------------------------------------------

qemu_pid() {
  pgrep -f 'qemu-system-x86_64.*-drive file=/storage/data.img' 2>/dev/null | head -1 || true
}

container_state() {
  dk inspect --format='{{.State.Status}}' "$CONTAINER" 2>/dev/null || true
}

running() { [[ "$(container_state)" == "running" ]]; }

require_stopped_other() {
  # Both launchers point at the same data.img; never let two of them exist.
  if dk ps -a --format '{{.Names}}' | grep -qx "$OTHER"; then
    cat >&2 <<EOF
Refusing to start: the omarchy-managed container '$OTHER' still exists.
It would run the same disk with -cpu host, and two containers on one
data.img corrupts it.

Stop/remove it first, then re-run:

    omarchy-windows-vm stop
    sudo docker rm -f $OTHER     # only if the container still exists afterwards
EOF
    exit 1
  fi
}

start_if_needed() {
  require_stopped_other
  if running; then
    echo "VM already running."
  else
    echo "Starting Windows VM..."
    compose up -d
  fi
}

# Is the guest's own RDP listener answering? A TLS handshake to the published
# port only completes once Windows is far enough along to serve RDP -- docker's
# port proxy alone would not complete one. This is the real readiness signal.
#
# Do NOT use dockur's "Windows started successfully" log line for this: power.sh
# emits it from the QEMU serial console as soon as the firmware hands off to the
# Windows bootloader (seconds after start), so connecting on it lands in a guest
# that is still booting and Windows logs the RDP session straight off
# (ERRINFO_LOGOFF_BY_USER).
guest_rdp_up() {
  command -v openssl >/dev/null || return 0
  timeout 6 openssl s_client -connect 127.0.0.1:3389 -brief </dev/null 2>&1 |
    grep -q 'CONNECTION ESTABLISHED'
}

wait_ready() {
  local count=0
  while :; do
    if [[ "$(container_state)" != "running" ]]; then
      echo "Container is no longer running — check: $0 guest-info" >&2
      return 1
    fi
    if guest_rdp_up; then
      sleep 5 # let the logon session settle before grabbing it over RDP
      return 0
    fi
    sleep 2
    ((++count > 90)) && { echo "Timeout: guest RDP did not answer within 3 minutes." >&2; return 1; }
  done
}

read_credential() {
  local key="$1" line k v
  [[ -r $CREDENTIALS ]] || return 1
  while IFS= read -r line || [[ -n $line ]]; do
    k=${line%%=*}
    [[ $k == "$key" ]] || continue
    v=${line#*=}
    printf '%s' "$v"
    return 0
  done <"$CREDENTIALS"
  return 1
}

detect_scale() {
  command -v hyprctl >/dev/null && command -v jq >/dev/null || return 0
  local scale pct
  scale=$(hyprctl monitors -j 2>/dev/null |
    jq -r '[.[] | select(.focused == true) | .scale][0] // 1' 2>/dev/null) || return 0
  [[ -n $scale ]] || return 0
  pct=$(awk -v v="$scale" 'BEGIN{printf "%d", v*100+0.5}')
  if ((pct >= 170)); then
    echo "/scale:180"
  elif ((pct >= 130)); then
    echo "/scale:140"
  fi
}

rdp_connect() {
  if ! command -v xfreerdp3 >/dev/null; then
    cat >&2 <<EOF
xfreerdp3 is not installed. Install it with:

    omarchy-pkg-add freerdp

Meanwhile the VM is reachable in the browser at $WEB_URL
EOF
    return 1
  fi

  local user pass
  user=$(read_credential USERNAME) || user="sral"
  pass=$(read_credential PASSWORD) || pass=""
  if [[ -z $pass ]]; then
    echo "No password in $CREDENTIALS — cannot connect over RDP." >&2
    echo "Use the web console instead: $WEB_URL" >&2
    return 1
  fi

  # FreeRDP 3 tries Kerberos before NTLM for NLA, and /etc/krb5.conf points at
  # MIT's sample realm; off-network that stalls ~23s per attempt. The VM uses a
  # local Windows account, so hand FreeRDP a realm-less config.
  mkdir -p "$(dirname "$KRB5_CONF")"
  if [[ ! -f $KRB5_CONF ]]; then
    printf '[libdefaults]\n  dns_lookup_kdc = false\n  dns_lookup_realm = false\n' >"$KRB5_CONF"
  fi
  export KRB5_CONFIG="$KRB5_CONF"

  local args=(
    "/u:$user"
    "/p:$pass"
    /v:127.0.0.1:3389
    -grab-keyboard
    /sound
    /microphone
    /clipboard
    /cert:ignore
    "/title:Windows VM - Omarchy"
    /dynamic-resolution
    /gfx:AVC444
    /floatbar:sticky:off,default:visible,show:fullscreen
  )
  local scale
  scale=$(detect_scale)
  [[ -n $scale ]] && args+=("$scale")

  # Args go in over stdin: /proc/<pid>/cmdline is world-readable, so passing the
  # password as /p:... would expose it to every local user. /args-from must stay
  # the only argument on FreeRDP's command line, so new flags belong in `args`.
  echo "Connecting to Windows over RDP (127.0.0.1:3389)..."

  local log rc=0
  log=$(mktemp)
  rdp_session "$log" "${args[@]}" || rc=$?

  # Windows logs an RDP session off when the same user's console session (the
  # guest logs in automatically at boot) is taken over mid-boot. Retry once
  # instead of making the user run the command again.
  if ((rc != 0)) && grep -q 'ERRINFO_LOGOFF_BY_USER' "$log"; then
    echo
    echo "Windows logged the session off (guest was still settling). Retrying in 8s..."
    sleep 8
    rc=0
    rdp_session "$log" "${args[@]}" || rc=$?
  fi
  rm -f "$log"
  return "$rc"
}

# Run one FreeRDP session, keeping its output visible while capturing it so the
# caller can tell *why* it ended. PIPESTATUS[1] is xfreerdp3's own exit code.
rdp_session() {
  local log="$1"
  shift
  printf '%s\n' "$@" | xfreerdp3 /args-from:stdin 2>&1 | tee "$log"
  return "${PIPESTATUS[1]}"
}

case "${1:-status}" in
launch)
  keep_alive=false
  [[ "${2:-}" == "--keep-alive" || "${2:-}" == "-k" ]] && keep_alive=true
  prime_sudo
  start_if_needed
  wait_ready
  if [[ $keep_alive == true ]]; then
    echo "VM stays running after RDP closes. Stop it with: $0 down"
  else
    echo "VM will auto-stop when RDP closes (use -k to keep it running)."
  fi
  if ! rdp_connect; then
    # No RDP client / no password: leave the VM up so the web console is usable.
    echo
    echo "VM left running for the web console: $WEB_URL"
    echo "Stop it later with: $0 down"
    exit 1
  fi
  if [[ $keep_alive == false ]]; then
    echo
    echo "Stopping Windows VM..."
    compose down && echo "Windows VM stopped."
  else
    echo
    echo "Windows VM is still running. Stop it with: $0 down"
  fi
  ;;
up)
  prime_sudo
  start_if_needed
  echo
  echo "Web console: $WEB_URL    RDP: $0 rdp"
  echo "Check the pinned CPU with: $0 verify"
  ;;
down)
  prime_sudo
  if running; then
    echo "Shutting the guest down (ACPI), up to 2 minutes..."
    compose down
  else
    echo "Not running."
    compose down >/dev/null 2>&1 || true
  fi
  ;;
rdp)
  if ! running; then
    echo "VM is not running. Start it with: $0 up   (or $0 launch)" >&2
    exit 1
  fi
  rdp_connect
  ;;
console)
  prime_sudo
  if ! running; then
    echo "VM is not running. Start it with: $0 up   (or $0 launch)" >&2
    exit 1
  fi
  xdg-open "$WEB_URL" >/dev/null 2>&1 &
  echo "Web console: $WEB_URL (noVNC, use the same Windows credentials)"
  ;;
status)
  pid="$(qemu_pid)"
  if [[ -n $pid ]]; then
    echo "cpu:  $(tr '\0' '\n' <"/proc/$pid/cmdline" | grep -A1 -x -- '-cpu' | tail -1)"
    echo "uuid: $(tr '\0' '\n' <"/proc/$pid/cmdline" | grep -A1 -x -- '-uuid' | tail -1)"
  else
    echo "QEMU: not running"
  fi
  if guest_rdp_up; then echo "guest RDP: answering on 127.0.0.1:3389"; else echo "guest RDP: not answering"; fi
  if docker_needs_sudo && [[ ! -t 0 ]]; then
    echo "(container state needs root: run '$0 status' in a terminal)"
    exit 0
  fi
  prime_sudo
  dk inspect --format='state={{.State.Status}} started={{.State.StartedAt}}' "$CONTAINER" 2>/dev/null ||
    echo "container '$CONTAINER' does not exist yet (run: $0 up)"
  if dk ps -a --format '{{.Names}}' | grep -qx "$OTHER"; then
    echo "warning: '$OTHER' (omarchy launcher, -cpu host) also exists — see '$0 up'" >&2
  fi
  ;;
verify)
  pid="$(qemu_pid)"
  if [[ -z $pid ]]; then
    echo "QEMU is not running. Start it with: $0 up   (or $0 launch)" >&2
    exit 1
  fi
  cmdline="$(tr '\0' '\n' <"/proc/$pid/cmdline")"
  printf '%s\n' "$cmdline" | grep -E -A1 -x -- '-(cpu|uuid|smbios|machine|tpmdev)' | sed 's/^/  /'
  cpu="$(printf '%s\n' "$cmdline" | grep -A1 -x -- '-cpu' | tail -1)"
  rc=0
  if [[ $cpu == "$EXPECTED_CPU"* ]]; then
    echo "OK: pinned CPU feature set '$EXPECTED_CPU' is in use."
  else
    echo "WARNING: expected '$EXPECTED_CPU', got '$cpu'" >&2
    rc=1
  fi
  if [[ $cpu == *"$EXPECTED_MODEL"* ]]; then
    echo "OK: guest is reported as an 8th gen Core ($EXPECTED_MODEL) - supported by Windows 11."
  else
    echo "WARNING: expected '$EXPECTED_MODEL' in the CPU string; Windows 11 will call the CPU unsupported." >&2
    rc=1
  fi
  if [[ $cmdline == *smm=on* ]]; then
    echo "OK: SMM is on, so Secure Boot is possible."
  else
    echo "WARNING: -machine has no smm=on; Secure Boot is off (BOOT_MODE not applied?)." >&2
    rc=1
  fi
  if [[ $cmdline == *'tpm-tis'* ]]; then
    echo "OK: vTPM 2.0 attached (-device tpm-tis)."
  else
    echo "WARNING: no TPM device in the QEMU command line." >&2
    rc=1
  fi
  if [[ $cmdline == *'/storage/windows_secure.rom'* ]]; then
    echo "OK: Secure Boot firmware in use (/storage/windows_secure.{rom,vars})."
  else
    echo "WARNING: plain OVMF firmware is in use, not windows_secure.*." >&2
    rc=1
  fi
  exit "$rc"
  ;;
guest-info)
  dk logs --tail 40 "$CONTAINER" 2>&1 | sed 's/^/  /'
  ;;
*)
  awk 'NR < 2 { next } /^set -euo/ { exit } { print }' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 2
  ;;
esac
