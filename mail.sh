#!/usr/bin/env bash
# Helper for the mailserver repo. Works whether or not the container is running,
# because it edits ./config, which the running server watches for changes.
set -euo pipefail
SELF=$(readlink -f "$0")        # resolve before cd, so calling ourselves works
cd "$(dirname "$SELF")"

IMAGE=ghcr.io/docker-mailserver/docker-mailserver:latest

# --env-file makes the helper use Rspamd (ENABLE_RSPAMD=1) instead of OpenDKIM
dms() {
  podman run --rm -i --env-file mailserver.env \
    -v "$PWD/config:/tmp/docker-mailserver" "$IMAGE" setup "$@"
}

usage() {
  cat <<EOF
usage: ./mail.sh <command>
  add-user <addr>            create a mailbox (prompts for password)
  add-limited <addr> <size>  create a receive-only mailbox with a size limit
  del-user <addr>            delete a mailbox account (mail files stay in data/)
  alias <alias> <target>     add an alias
  dkim                       generate DKIM keys (if missing) and print the DNS value
  dkim-js                    print "var DKIM = ..." for dnscontrol (dkim.js)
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
  add-limited)   # only adds what is missing; the send block needs down + up
    addr=${1:?address required} size=${2:?size required, e.g. 500M}
    grep -qs "^$addr|" config/postfix-accounts.cf || bash "$SELF" add-user "$addr"
    grep -qsxF "$addr:$size" config/dovecot-quotas.cf || dms quota set "$addr" "$size"
    grep -qsF "$addr" config/postfix-send-access.cf ||
      echo "$addr REJECT" >> config/postfix-send-access.cf   # "setup email restrict" needs a running Postfix
    ;;
  del-user)
    dms email del -y "${1:?address required}"
    ;;
  alias)
    dms alias add "${1:?alias required}" "${2:?target required}"
    ;;
  dkim)
    compgen -G 'config/rspamd/dkim/*.public.dns.txt' >/dev/null || dms config dkim
    echo "--- DKIM TXT value ---"
    bash "$SELF" dkim-js | sed 's/^var DKIM = "//; s/";$//'
    ;;
 dkim-js)
    f=$(compgen -G 'config/rspamd/dkim/*.public.dns.txt' | head -1) || true
    [[ -n $f ]] || { echo "no DKIM key yet, run: $SELF dkim" >&2; exit 1; }
    val=$(tr -d '\n' < "$f")
    [[ $val == v=DKIM1* ]] || { echo "unexpected DKIM file format: $f" >&2; exit 1; }
    printf 'var DKIM = "%s";\n' "$val"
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
    exit 1
    ;;
esac#!/usr/bin/env bash
# Helper for the mailserver repo. Works whether or not the container is running,
# because it edits ./config, which the running server watches for changes.
set -euo pipefail
SELF=$(readlink -f "$0")        # resolve before cd, so calling ourselves works
cd "$(dirname "$SELF")"

IMAGE=ghcr.io/docker-mailserver/docker-mailserver:latest

# --env-file makes the helper use Rspamd (ENABLE_RSPAMD=1) instead of OpenDKIM
dms() {
  podman run --rm -i --env-file mailserver.env \
    -v "$PWD/config:/tmp/docker-mailserver" "$IMAGE" setup "$@"
}

usage() {
  cat <<EOF
usage: ./mail.sh <command>
  add-user <addr>            create a mailbox (prompts for password)
  add-limited <addr> <size>  create a receive-only mailbox with a size limit
  del-user <addr>            delete a mailbox account (mail files stay in data/)
  alias <alias> <target>     add an alias
  dkim                       generate DKIM keys (if missing) and print the DNS value
  dkim-js                    print "var DKIM = ..." for dnscontrol (dkim.js)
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
  add-limited)   # only adds what is missing; the send block needs down + up
    addr=${1:?address required} size=${2:?size required, e.g. 500M}
    grep -qs "^$addr|" config/postfix-accounts.cf || bash "$SELF" add-user "$addr"
    grep -qsxF "$addr:$size" config/dovecot-quotas.cf || dms quota set "$addr" "$size"
    grep -qsF "$addr" config/postfix-send-access.cf ||
      echo "$addr REJECT" >> config/postfix-send-access.cf   # "setup email restrict" needs a running Postfix
    ;;
  del-user)
    dms email del -y "${1:?address required}"
    ;;
  alias)
    dms alias add "${1:?alias required}" "${2:?target required}"
    ;;
  dkim)
    compgen -G 'config/rspamd/dkim/*.public.dns.txt' >/dev/null || dms config dkim
    echo "--- DKIM TXT value ---"
    bash "$SELF" dkim-js | sed 's/^var DKIM = "//; s/";$//'
    ;;
 dkim-js)
    f=$(compgen -G 'config/rspamd/dkim/*.public.dns.txt' | head -1) || true
    [[ -n $f ]] || { echo "no DKIM key yet, run: $SELF dkim" >&2; exit 1; }
    val=$(tr -d '\n' < "$f")
    [[ $val == v=DKIM1* ]] || { echo "unexpected DKIM file format: $f" >&2; exit 1; }
    printf 'var DKIM = "%s";\n' "$val"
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
    exit 1
    ;;
esac
