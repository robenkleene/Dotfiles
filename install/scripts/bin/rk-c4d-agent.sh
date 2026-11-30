#!/usr/bin/env bash

# Starts, checks, and shares the headless Cinema 4D Agent that runs on the Mac
# holding the Agentic license, for MCP clients such as Claude Code.
#
# Usage:
#     rk-c4d-agent.sh mcp                   # the MCP server to register with clients
#     rk-c4d-agent.sh status
#     rk-c4d-agent.sh lock [--wait <seconds>]
#     rk-c4d-agent.sh unlock
#     rk-c4d-agent.sh dir                   # this session's folder on the Mac
#     rk-c4d-agent.sh host                  # the Mac the Agent runs on
#     rk-c4d-agent.sh start
#     rk-c4d-agent.sh stop
#
# `mcp` runs a relay (`nobin/rk-c4d-agent-relay.py`) that answers the MCP
# handshake itself, and only starts the Agent and takes the lock when a tool is
# first called. It reaches the Agent's MCP server, which only listens on the
# Mac's loopback interface, through Maxon's own stdio relay run over SSH.
#
# A license runs one Agent, and every MCP tool acts on its active document, so
# two clients working at once switch documents under each other and invalidate
# each other's handles. `lock` gives the Agent to one Claude session at a time.
# The lock names the session's `claude` process, so a lock left behind by a
# session that has exited is taken over instead of blocking forever. So is a
# lock nobody has used for 10 minutes, e.g., one a session took and then never
# called a tool with, since the relay marks the lock as used at least every
# few minutes for as long as it's working.
#
# Environment:
#     C4D_AGENT_HOST       the Mac running the Agent (default: mac-mini)
#     C4D_AGENT_PORT       the Agent's MCP port (default: 5560)
#     C4D_AGENT_SHUTDOWN   seconds the lock is unused before the Agent is stopped
#                          (default: 3600)

set -euo pipefail

host=${C4D_AGENT_HOST:-mac-mini}
port=${C4D_AGENT_PORT:-5560}
agent="/Applications/Maxon Cinema 4D 2027/Cinema 4D Agent.app/Contents/MacOS/Cinema 4D Agent"
script_name=$(basename -- "$0")
# Seconds without the lock being marked as used before anyone can take it over
lock_expiry=600
# Every call shares one connection to the Mac, since each new one costs about
# half a second, and many waiting sessions opening connections at once run into
# `sshd`'s `MaxStartups` limit, which drops connections at random
ssh_options=(
  -o BatchMode=yes
  -o ControlMaster=auto
  -o "ControlPath=$HOME/.ssh/rk-c4d-agent-%C"
  -o ControlPersist=10m
)

# Everything that has to run on the Mac, as one script so it can be sent over
# `ssh` on stdin. It runs under macOS's `/bin/bash` 3.2, so it avoids anything
# newer.
mac_script=$(
  cat <<'EOF'
set -euo pipefail
agent="/Applications/Maxon Cinema 4D 2027/Cinema 4D Agent.app/Contents/MacOS/Cinema 4D Agent"
relay="/Applications/Maxon Cinema 4D 2027/resource/mxn_plugins/mcp_adapter/scripts/stdio_relay.py"
state="$HOME/Library/Caches/rk-c4d-agent"
log="$HOME/Library/Logs/rk-c4d-agent.log"
command=$1
port=$2
shift 2
mkdir -p "$state/waiting"

listening() {
  lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1
}

# Anchored to the start of the command line, since the watcher below has the
# Agent's path among its arguments
agent_pid() {
  pgrep -f "^$agent" | head -n 1 || true
}

# Serializes changes to an existing lock's holder file, waiting out a caller
# that holds the guard, and clearing one left behind by a caller that died
guard() {
  local tries=0
  until mkdir "$state/guard" 2>/dev/null; do
    if [[ -n $(find "$state/guard" -maxdepth 0 -mmin +1 2>/dev/null) ]]; then
      rmdir "$state/guard" 2>/dev/null || true
    fi
    tries=$((tries + 1))
    ((tries < 50)) || exit 1
    sleep 0.2
  done
  trap 'rmdir "$state/guard"' EXIT
}

# Holder files are three lines: the holder's id, its working directory, and
# when it started holding or waiting
describe() {
  local file=$1
  local id cwd since
  { read -r id; read -r cwd; read -r since; } <"$file" || return 0
  echo "$id for $((($(date +%s) - since) / 60))m, in $cwd"
}

case "$command" in
  start)
    # Stops the Agent once nobody has held or waited for the lock for `$1`
    # seconds, since it can go unused for months between bursts of work.
    # Waiting entries count only while their waiter keeps refreshing them, so
    # one left by a waiter that was killed can't keep the Agent running.
    ensure_watcher() {
      pgrep -f rk-c4d-agent-watch >/dev/null && return 0
      nohup bash -c '
        state=$1 agent=$2 idle=$3
        last=$(date +%s)
        while pgrep -f "^$agent" >/dev/null; do
          sleep 30
          if [[ -d $state/lock || -n $(find "$state/waiting" -type f -mmin -2) ]]; then
            last=$(date +%s)
          elif (($(date +%s) - last > idle)); then
            pkill -f "^$agent"
            exit 0
          fi
        done
      ' rk-c4d-agent-watch "$state" "$agent" "$1" >/dev/null 2>&1 &
    }
    if listening; then
      ensure_watcher "$1"
      exit 0
    fi
    # `mkdir` is atomic, so only one caller launches the Agent, and the others
    # wait for it to come up. A guard older than the startup timeout is from a
    # caller that died.
    if [[ -n $(find "$state/starting" -maxdepth 0 -mmin +3 2>/dev/null) ]]; then
      rmdir "$state/starting"
    fi
    if mkdir "$state/starting" 2>/dev/null; then
      trap 'rmdir "$state/starting"' EXIT
      if [[ -z $(agent_pid) ]]; then
        nohup "$agent" </dev/null >"$log" 2>&1 &
      fi
    fi
    for _ in $(seq 1 60); do
      if listening; then
        ensure_watcher "$1"
        exit 0
      fi
      sleep 2
    done
    if [[ -n $(agent_pid) ]]; then
      echo "error: the Agent is running but its MCP server isn't listening on port $port, check that it's enabled with \`Cinema 4D Agent --configure_mcp\`, and see $log" >&2
    else
      echo "error: the Agent exited during startup, see $log" >&2
    fi
    exit 1
    ;;
  stop)
    pid=$(agent_pid)
    [[ -n $pid ]] && kill "$pid"
    exit 0
    ;;
  status)
    pid=$(agent_pid)
    if [[ -z $pid ]]; then
      echo "agent: stopped"
    elif listening; then
      echo "agent: running (pid $pid), MCP on 127.0.0.1:$port"
    else
      echo "agent: running (pid $pid), MCP not listening on port $port"
    fi
    if [[ -f $state/lock/holder ]]; then
      echo "lock: $(describe "$state/lock/holder")"
    else
      echo "lock: free"
    fi
    find "$state/waiting" -type f -mmin -2 | while read -r file; do
      echo "waiting: $(describe "$file")"
    done
    ;;
  upstream)
    token=$(echo "$HOME/Library/Preferences/Maxon/Maxon Cinema 4D 2027_"*_m/prefs/mcp/token)
    exec /usr/bin/python3 "$relay" "http://127.0.0.1:$port/mcp" --token-file "$token"
    ;;
  dir)
    mkdir -p "/tmp/c4d-agent/$1"
    echo "/tmp/c4d-agent/$1"
    ;;
  hostname)
    hostname -s
    ;;
  alive)
    # A pid only counts if it's still a `claude` process, since pids are reused
    if [[ $(ps -o comm= -p "$1" 2>/dev/null) == *claude ]]; then
      echo alive
    else
      echo dead
    fi
    ;;
  lock-read)
    head -n 1 "$state/lock/holder" 2>/dev/null || true
    ;;
  lock-take)
    mkdir "$state/lock" 2>/dev/null || exit 1
    printf '%s\n%s\n%s\n' "$1" "$2" "$(date +%s)" >"$state/lock/holder"
    ;;
  lock-age)
    # Seconds since the holder last marked the lock as used
    if [[ -f $state/lock/holder ]]; then
      echo $(($(date +%s) - $(stat -f %m "$state/lock/holder")))
    fi
    ;;
  lock-steal)
    # Replace the holder only if it's still the stale one that was checked,
    # and, when taking over for age, still unused for `$4` seconds, so two
    # callers taking over the same lock can't both win, and a holder that
    # marks it as used just in time keeps it
    guard
    [[ $(head -n 1 "$state/lock/holder" 2>/dev/null) == "$1" ]] || exit 1
    if [[ -n ${4:-} ]]; then
      (($(date +%s) - $(stat -f %m "$state/lock/holder") > $4)) || exit 1
    fi
    printf '%s\n%s\n%s\n' "$2" "$3" "$(date +%s)" >"$state/lock/holder"
    ;;
  lock-touch)
    # Mark the lock as used, exiting 1 if it's no longer `$1`'s
    guard
    [[ $(head -n 1 "$state/lock/holder" 2>/dev/null) == "$1" ]] || exit 1
    touch "$state/lock/holder"
    ;;
  lock-release)
    guard
    if [[ $(head -n 1 "$state/lock/holder" 2>/dev/null) == "$1" ]]; then
      rm -rf "$state/lock"
    fi
    ;;
  wait-add)
    # An existing entry is only touched, so it keeps when the wait started
    if [[ -f $state/waiting/$1 ]]; then
      touch "$state/waiting/$1"
    else
      printf '%s\n%s\n%s\n' "$1" "$2" "$(date +%s)" >"$state/waiting/$1"
    fi
    ;;
  wait-remove)
    rm -f "$state/waiting/$1"
    ;;
esac
EOF
)

usage() {
  echo "usage: $script_name mcp | status | lock [--wait <seconds>] | unlock | dir | host | start | stop" >&2
}

# Run on this machine when it's the Mac with the Agent installed
is_mac=false
[[ -x "$agent" ]] && is_mac=true

# Arguments go through the remote shell, so they're quoted for it, since the
# working directories passed for the lock can hold spaces
on_mac() {
  if $is_mac; then
    bash -s -- "$1" "$port" "${@:2}" <<<"$mac_script"
  else
    ssh "${ssh_options[@]}" "$host" "bash -s -- $(printf '%q ' "$1" "$port" "${@:2}")" <<<"$mac_script"
  fi
}

# The Mac the Agent runs on, as `ssh` and `scp` take it
print_host() {
  if $is_mac; then
    echo localhost
  else
    echo "$host"
  fi
}

# The Claude session a lock belongs to is the nearest `claude` ancestor, since
# each command a session runs is a new shell under the same `claude` process,
# and so is the MCP relay
claude_pid() {
  local pid=$$
  while [[ $pid -gt 1 ]]; do
    if [[ $(ps -o comm= -p "$pid") == *claude ]]; then
      echo "$pid"
      return 0
    fi
    pid=$(ps -o ppid= -p "$pid" | tr -d ' ')
  done
  echo "error: not running inside a Claude session, so there's no session to hold the lock" >&2
  return 1
}

# The relay pins its session's id in `RK_C4D_AGENT_SESSION` when it starts,
# since by the time it releases the lock at exit, `claude` may be gone
session_id() {
  if [[ -n ${RK_C4D_AGENT_SESSION:-} ]]; then
    echo "$RK_C4D_AGENT_SESSION"
  else
    echo "$(hostname -s):$(claude_pid)"
  fi
}

# Anything that can't be checked counts as alive, since taking over the lock
# from a live session is worse than waiting on a dead one
mac_hostname=
holder_alive() {
  local holder=$1
  local holder_host=${holder%:*}
  local holder_pid=${holder##*:}
  local state
  if [[ -z $mac_hostname ]]; then
    mac_hostname=$(on_mac hostname) || return 0
  fi
  if [[ $holder_host == "$(hostname -s)" ]]; then
    [[ $(ps -o comm= -p "$holder_pid" 2>/dev/null) == *claude ]]
  elif [[ $holder_host == "$mac_hostname" ]]; then
    state=$(on_mac alive "$holder_pid") || return 0
    [[ $state == alive ]]
  else
    return 0
  fi
}

lock() {
  local wait=0
  if [[ ${1:-} == --wait ]]; then
    wait=${2:?--wait needs a number of seconds}
  fi
  local me
  me=$(session_id)
  local deadline=$((SECONDS + wait))
  local holder
  local age
  local waiting=false
  while true; do
    if on_mac lock-take "$me" "$PWD"; then
      echo "locked by $me"
      return 0
    fi
    # A failed connection is retried on the next pass, rather than ending a
    # wait that could have lasted hours. An empty holder is a lock being
    # taken or released right now.
    if ! holder=$(on_mac lock-read); then
      holder="(couldn't reach $host)"
    elif [[ $holder == "$me" ]]; then
      echo "already locked by $me"
      return 0
    elif [[ -n $holder ]] && ! holder_alive "$holder"; then
      if on_mac lock-steal "$holder" "$me" "$PWD"; then
        echo "locked by $me, taking over from $holder, which has exited"
        return 0
      fi
      continue
    elif [[ -n $holder ]] && age=$(on_mac lock-age) && ((${age:-0} > lock_expiry)); then
      if on_mac lock-steal "$holder" "$me" "$PWD" "$lock_expiry"; then
        echo "locked by $me, taking over from $holder, which hadn't used it for $((age / 60))m"
        return 0
      fi
      continue
    fi
    if [[ $SECONDS -ge $deadline ]]; then
      echo "error: timed out waiting for the Cinema 4D Agent, held by $holder" >&2
      return 75
    fi
    # Refreshed on every pass, since an entry that stops being refreshed is
    # from a waiter that was killed
    on_mac wait-add "$me" "$PWD" || true
    if ! $waiting; then
      waiting=true
      # The trap runs after this function's locals are gone, so the id is
      # expanded into it now. Signals exit too, so the trap still runs.
      trap "on_mac wait-remove $(printf '%q' "$me") || true" EXIT
      trap 'exit 143' TERM INT HUP
    fi
    sleep 10
  done
}

case "${1:-}" in
  mcp)
    script=$(realpath -- "$0")
    exec python3 -I "$(dirname -- "$script")/nobin/rk-c4d-agent-relay.py" "$script"
    ;;
  upstream)
    # Maxon's stdio relay to the Agent's MCP server, for the relay to talk to.
    # Its stdin carries the MCP messages, so the Mac script goes in as an
    # argument instead.
    if $is_mac; then
      exec bash -c "$mac_script" "$script_name" upstream "$port"
    else
      exec ssh "${ssh_options[@]}" -o ServerAliveInterval=30 "$host" \
        "bash -c $(printf '%q' "$mac_script") $script_name upstream $port"
    fi
    ;;
  whoami)
    session_id
    ;;
  start)
    on_mac start "${C4D_AGENT_SHUTDOWN:-3600}"
    ;;
  status)
    echo "host: $(print_host)"
    on_mac status
    ;;
  host)
    print_host
    ;;
  fetch)
    # Copies files from the Agent's Mac into a local folder, for the relay
    dest=${2:?usage: $script_name fetch <dir> <path>...}
    files=("${@:3}")
    mkdir -p "$dest"
    if $is_mac; then
      cp -- "${files[@]}" "$dest/"
    else
      scp -q "${ssh_options[@]}" "${files[@]/#/$host:}" "$dest/"
    fi
    ;;
  lock)
    lock "${@:2}"
    ;;
  unlock)
    on_mac lock-release "$(session_id)"
    ;;
  touch)
    # Mark this session's lock as used, exiting 1 if it no longer holds it
    on_mac lock-touch "$(session_id)"
    ;;
  dir)
    id=$(session_id)
    on_mac dir "${id/:/-}"
    ;;
  stop)
    holder=$(on_mac lock-read)
    if [[ -n $holder ]] && holder_alive "$holder"; then
      echo "error: the Cinema 4D Agent is locked by $holder, so it's still in use" >&2
      exit 75
    fi
    on_mac stop
    ;;
  -h | --help)
    usage
    ;;
  *)
    usage
    exit 64
    ;;
esac
