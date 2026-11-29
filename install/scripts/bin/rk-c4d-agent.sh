#!/usr/bin/env bash

# Starts, checks, and shares the headless Cinema 4D Agent that runs on the Mac
# holding the Agentic license, for MCP clients such as Claude Code.
#
# Usage:
#     rk-c4d-agent.sh start                 # start the Agent and the tunnel if needed
#     rk-c4d-agent.sh status
#     rk-c4d-agent.sh lock [--wait <seconds>]
#     rk-c4d-agent.sh unlock
#     rk-c4d-agent.sh stop
#     rk-c4d-agent.sh token                 # print the MCP access token
#
# The Agent's MCP server only listens on the Mac's loopback interface, so from
# any other machine it's reached through an SSH tunnel on the same port.
#
# A license runs one Agent, and every MCP tool acts on its active document, so
# two clients working at once switch documents under each other and invalidate
# each other's handles. `lock` gives the Agent to one Claude session at a time.
# The lock names the session's `claude` process, so a lock left behind by a
# session that has exited is taken over instead of blocking forever.
#
# Environment:
#     C4D_AGENT_HOST   the Mac running the Agent (default: mac-mini)
#     C4D_AGENT_PORT   the Agent's MCP port (default: 5560)

set -euo pipefail

host=${C4D_AGENT_HOST:-mac-mini}
port=${C4D_AGENT_PORT:-5560}
agent="/Applications/Maxon Cinema 4D 2027/Cinema 4D Agent.app/Contents/MacOS/Cinema 4D Agent"
script_name=$(basename -- "$0")

# Everything that has to run on the Mac, as one script so it can be sent over
# `ssh` on stdin. It runs under macOS's `/bin/bash` 3.2, so it avoids anything
# newer.
mac_script=$(
  cat <<'EOF'
set -euo pipefail
agent="/Applications/Maxon Cinema 4D 2027/Cinema 4D Agent.app/Contents/MacOS/Cinema 4D Agent"
state="$HOME/Library/Caches/rk-c4d-agent"
log="$HOME/Library/Logs/rk-c4d-agent.log"
command=$1
port=$2
shift 2
mkdir -p "$state"

listening() {
  lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1
}

agent_pid() {
  pgrep -f "$agent" | head -n 1 || true
}

case "$command" in
  start)
    listening && exit 0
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
      listening && exit 0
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
    ;;
  token)
    cat "$HOME/Library/Preferences/Maxon/Maxon Cinema 4D 2027_"*_m/prefs/mcp/token
    ;;
  hostname)
    hostname -s
    ;;
  alive)
    # A pid only counts if it's still a `claude` process, since pids are reused
    [[ $(ps -o comm= -p "$1" 2>/dev/null) == *claude ]]
    ;;
  lock-read)
    cat "$state/lock/holder" 2>/dev/null || true
    ;;
  lock-take)
    mkdir "$state/lock" 2>/dev/null || exit 1
    echo "$1" >"$state/lock/holder"
    ;;
  lock-steal)
    # Replace the holder only if it's still the stale one that was checked, so
    # two callers taking over the same stale lock can't both win
    mkdir "$state/steal" 2>/dev/null || exit 1
    trap 'rmdir "$state/steal"' EXIT
    [[ $(cat "$state/lock/holder" 2>/dev/null) == "$1" ]] || exit 1
    echo "$2" >"$state/lock/holder"
    ;;
  lock-release)
    if [[ $(cat "$state/lock/holder" 2>/dev/null) == "$1" ]]; then
      rm -rf "$state/lock"
    fi
    ;;
esac
EOF
)

usage() {
  echo "usage: $script_name start | status | lock [--wait <seconds>] | unlock | stop | token" >&2
}

# Run on this machine when it's the Mac with the Agent installed
is_mac=false
[[ -x "$agent" ]] && is_mac=true

on_mac() {
  if $is_mac; then
    bash -s -- "$1" "$port" "${@:2}" <<<"$mac_script"
  else
    ssh -o BatchMode=yes "$host" bash -s -- "$1" "$port" "${@:2}" <<<"$mac_script"
  fi
}

tunnel_up() {
  nc -z 127.0.0.1 "$port" 2>/dev/null
}

start_tunnel() {
  tunnel_up && return 0
  # A concurrent caller may win the port, which `ExitOnForwardFailure` turns
  # into a failure here, so check again rather than trusting the exit status.
  # The forward binds only `127.0.0.1`, since with `localhost` concurrent
  # callers each bind one of IPv4 and IPv6, and both count as success.
  ssh -f -N -o BatchMode=yes -o ExitOnForwardFailure=yes \
    -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
    -L "127.0.0.1:$port:127.0.0.1:$port" "$host" 2>/dev/null || true
  for _ in 1 2 3 4 5; do
    tunnel_up && return 0
    sleep 1
  done
  echo "error: couldn't open the tunnel to $host on port $port" >&2
  return 1
}

# The Claude session a lock belongs to is the nearest `claude` ancestor, since
# each command a session runs is a new shell under the same `claude` process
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

holder_alive() {
  local holder=$1
  local holder_host=${holder%:*}
  local holder_pid=${holder##*:}
  if [[ $holder_host == "$(hostname -s)" ]]; then
    [[ $(ps -o comm= -p "$holder_pid" 2>/dev/null) == *claude ]]
  elif [[ $holder_host == "$(on_mac hostname)" ]]; then
    on_mac alive "$holder_pid"
  else
    # Can't check a session on another machine, so assume it's alive
    return 0
  fi
}

lock() {
  local wait=0
  if [[ ${1:-} == --wait ]]; then
    wait=${2:?--wait needs a number of seconds}
  fi
  local me
  me="$(hostname -s):$(claude_pid)"
  local deadline=$((SECONDS + wait))
  local holder
  while true; do
    if on_mac lock-take "$me"; then
      echo "locked by $me"
      return 0
    fi
    holder=$(on_mac lock-read)
    if [[ $holder == "$me" ]]; then
      echo "already locked by $me"
      return 0
    fi
    # An empty holder is a lock being taken or released right now
    if [[ -n $holder ]] && ! holder_alive "$holder"; then
      if on_mac lock-steal "$holder" "$me"; then
        echo "locked by $me, taking over from $holder, which has exited"
        return 0
      fi
      continue
    fi
    if [[ $SECONDS -ge $deadline ]]; then
      echo "error: the Cinema 4D Agent is locked by another Claude session, $holder" >&2
      return 75
    fi
    sleep 10
  done
}

case "${1:-}" in
  start)
    on_mac start
    $is_mac || start_tunnel
    echo "ready on 127.0.0.1:$port"
    ;;
  status)
    on_mac status
    if ! $is_mac; then
      if tunnel_up; then
        echo "tunnel: up on 127.0.0.1:$port"
      else
        echo "tunnel: down"
      fi
    fi
    holder=$(on_mac lock-read)
    echo "lock: ${holder:-free}"
    ;;
  lock)
    lock "${@:2}"
    ;;
  unlock)
    on_mac lock-release "$(hostname -s):$(claude_pid)"
    ;;
  stop)
    holder=$(on_mac lock-read)
    if [[ -n $holder ]] && holder_alive "$holder"; then
      echo "error: the Cinema 4D Agent is locked by $holder, so it's still in use" >&2
      exit 75
    fi
    on_mac stop
    $is_mac || pkill -f -- "-L 127.0.0.1:$port:127.0.0.1:$port $host" || true
    ;;
  token)
    on_mac token
    ;;
  -h | --help)
    usage
    ;;
  *)
    usage
    exit 64
    ;;
esac
