#!/usr/bin/env bash
# Creates the accounts and DKIM key that are missing, then (re)starts the server.
# Safe to run again.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

ACCOUNTS=(xarxax@xarxax.xyz)
LIMITED=("business@xarxax.xyz 500M" "consultant@xarxax.xyz 500M")   # size-limited

grep -q '^SPOOF_PROTECTION=1' mailserver.env ||
  { echo "set SPOOF_PROTECTION=1 in mailserver.env first" >&2; exit 1; }

mkdir -p config
for a in "${ACCOUNTS[@]}"; do
  grep -qs "^$a|" config/postfix-accounts.cf || ./mail.sh add-user "$a"
done
for l in "${LIMITED[@]}"; do
  read -r addr size <<< "$l"
  ./mail.sh add-limited "$addr" "$size"
done

./mail.sh dkim
./mail.sh down || true
./mail.sh up
