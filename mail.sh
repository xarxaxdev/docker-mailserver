#!/usr/bin/env bash
# Helper for the mailserver repo. Works whether or not the container is running,
# because it edits ./config, which the running server watches for changes.
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=ghcr.io/docker-mailserver/docker-mailserver:latest

dms() {
  podman run --rm -i -v "$PWD/config:/tmp/docker-mailserver" "$IMAGE" setup "$@"
}

usage() {
  cat <<EOF
usage: ./mail.sh <command>
  add-user <addr>            create a mailbox (prompts for password)
  alias <alias> <target>     add an alias
  dkim                       generate DKIM keys and print the DNS record
  up | down | logs           manage the container
  list                       list mailboxes
EOF
}

cmd=${1:-}
shift || true

case "$cmd" in
  add-user)
    addr=${1:?address required}
    read -rsp "password for $addr: " pw; echo
    dms email add "$addr" "$pw"
    ;;
  del-user)
    dms email del -y "${1:?address required}"
    ;;
  alias)
    dms alias add "${1:?alias required}" "${2:?target required}"
    ;;
  dkim)
    dms config dkim
    echo "--- publish this as a TXT record ---"
    cat config/rspamd/dkim/*.txt 2>/dev/null || echo "(no .txt found, check config/)"
    ;;
  list)
    dms email list
    ;;
  up)
    mkdir -p data/mail-data data/mail-state data/mail-logs config
    podman compose up -d
    ;;
  down)
    podman compose down
    ;;
  logs)
    podman logs -f --tail 100 mailserver
    ;;
  *)
    usage
    ;;
esac
