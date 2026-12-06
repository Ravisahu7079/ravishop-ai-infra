#!/bin/bash
# Self-heal: restart a container if its health endpoint keeps failing.
# Run every minute from cron (see ansible/roles/app/tasks/main.yml).

# Cron has a minimal PATH, so set it explicitly
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Maintenance switch: create this file to pause self-healing
[ -f /etc/self_heal.disabled ] && exit 0

# Allow only one run at a time (skip if the previous run is still going)
exec 9> /var/lock/self_heal.lock
flock -n 9 || exit 0

RETRIES=3

log() {
  logger -t self_heal "$1"
}

healthy() {
  for _ in $(seq 1 "$RETRIES"); do
    if curl -fsS --max-time 3 "$1" > /dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

check() {
  name="$1"
  url="$2"

  # Skip containers that do not exist on this server
  docker inspect "$name" > /dev/null 2>&1 || return

  if ! healthy "$url"; then
    log "$name failed $RETRIES health checks, restarting"
    if ! out=$(docker restart "$name" 2>&1); then
      log "restart of $name failed: $out"
    fi
  fi
}

check ravishop-ai http://localhost:5000/health
check prometheus http://localhost:9090/-/healthy
check grafana http://localhost:3000/api/health
