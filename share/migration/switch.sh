#!/bin/bash
# Run from a protected shell on the website host during a write freeze.
set -euo pipefail
umask 077
cd "$HOME/.local/share/vhttpd-workbench/instances/website"
ops=/opt/vhttpd-website-ops
dir=apps/share
stage=$HOME/mdx-canary
backup=$stage/rollback
probe(){
  for port in 27569 29365 30185; do
    curl -sS -o /dev/null -m 3 -w '%{http_code} ' "http://127.0.0.1:$port/" || return 1
    curl -sS -m 6 "http://127.0.0.1:$port/"|sha256sum || return 1
  done
}
stop(){
  local pid
  pid=$(cat .runtime/vhttpd.pid)
  [[ "$pid" =~ ^[1-9][0-9]+$ ]] && grep -aq 'instances/website/vhttpd.toml' "/proc/$pid/cmdline" || return 1
  kill -TERM "$pid"
}
restore(){
  cp -p "$backup/run" "$ops/run"
  cp -p "$backup/vhttpd.toml" .
  cp -p "$backup/"{component.toml,app.mts} "$dir/"
  stop || true
  echo restored
}
if [[ ${1:-} == rollback ]]; then restore; exit; fi
mkdir "$backup"
cp -p "$ops/run" vhttpd.toml "$dir/"{component.toml,app.mts} "$backup/"
probe > "$backup/before"
grep -aq 'instances/website/vhttpd.toml' /proc/$(cat .runtime/vhttpd.pid)/cmdline
sed '/^exec /i export PGSSLMODE=verify-full PGSSLROOTCERT=$HOME/.config/markdocx/ca.crt PGPASSFILE=$HOME/.config/markdocx/pgpass PGCONNECT_TIMEOUT=6' "$ops/run" > "$backup/newrun"
bash -n "$backup/newrun"
cat vhttpd.toml <(echo) "$stage/resource.toml" > "$backup/newconf"
trap 'restore' ERR
install -m 700 "$backup/newrun" "$ops/run"
install -m 600 "$backup/newconf" vhttpd.toml
touch "$dir/readonly"
install -m 600 "$stage/legacy.sha256" "$dir/"
install -m 600 "$stage/altare.mjs" "$dir/altare.mjs"
install -m 600 "$stage/component.toml" "$dir/"
stop
for i in {1..60}; do
  sleep 1
  if curl -sf -m 3 http://127.0.0.1:27569/_share/host-v2.js -o "$backup/probe.js" && cmp "$backup/probe.js" "$dir/host-v2.js";then
    probe > "$backup/after"
    cmp "$backup/before" "$backup/after"
    trap - ERR
    echo "PASS after ${i}s"; cat "$backup/after"; exit 0
  fi
done
false
