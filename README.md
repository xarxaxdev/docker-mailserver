# Mail server runbook (docker-mailserver, rootless podman, behind Traefik)

Everything in this repo is automated except the steps below, which live outside
the VPS (DNS, RackNerd) or need a secret typed by hand.

Stack: docker-mailserver (Postfix + Dovecot + Rspamd). TLS cert comes from
Traefik (Let's Encrypt, HTTP-01) and is exported by `traefik-certs-dumper` into the
`traefik_certs` volume. Mail clients: IMAP 993, SMTP 465, both SSL/TLS, username =
full address.

## One-time manual steps, in this order

### 1. RackNerd: reverse DNS (PTR)
Client area > the VPS > Network > Reverse DNS > Edit > `mail.xarxax.xyz`.
The A record for `mail` must point to the same IP (forward and reverse must match).
A new IP (migration or reinstall) needs this again.

### 2. Porkbun: DNS records
Domain details > DNS records (Porkbun host field = name without the domain).

| Type | Host | Value |
|------|------|-------|
| A    | mail | VPS IPv4 |
| MX   | (blank) | `mail.xarxax.xyz`, priority 10 |
| TXT  | (blank) | `v=spf1 mx -all` |
| TXT  | `_dmarc` | `v=DMARC1; p=quarantine; adkim=s; aspf=s` |
| TXT  | `mail._domainkey` | value printed by `./mail.sh dkim` (check the exact name in `config/rspamd/dkim/*.txt`) |

Delete leftovers from earlier servers (old DKIM TXTs, autoconfig/autodiscover
CNAMEs). Check with `doggo TXT <name> @curitiba.ns.porkbun.com`, since resolvers cache
negative answers for a while.

### 3. VPS firewall and ports (already in Traefik `bootstrap.sh`, verify)
- `sysctl net.ipv4.ip_unprivileged_port_start` must be 24 or lower (rootless bind of 25).
- `sudo ufw allow 25,80,443,465,993/tcp`. Editing the script does not change a running
  firewall, so re-run it or run `ufw allow` by hand.

### 4. Certificate must exist before the first real start
`compose.yml` carries Traefik labels for `mail.xarxax.xyz`, so Traefik issues and renews
the cert on its own once the container is up. The A record must already resolve.
Check: `podman exec mailserver ls /certs/mail.xarxax.xyz` (cert.pem and key.pem).
Let's Encrypt allows only 5 failed validations per hour per name, so fix DNS
before retrying.

### 5. Account and DKIM (done by `setup_mail` in Traefik `setup.sh`)
- The container shuts down after 120 s without any account, so create it before `up`:
  `./mail.sh add-user xarxax@xarxax.xyz` (prompts for the password).
- `./mail.sh dkim`, then publish the printed TXT (step 2).
- Aliases: `./mail.sh alias me@xarxax.xyz xarxax@xarxax.xyz`.

### 6. Mail client
Thunderbird: configure manually, no autoconfig. IMAP `mail.xarxax.xyz:993`, SMTP
`mail.xarxax.xyz:465`, SSL/TLS, normal password, username = **full address**.
If login fails after a server change, delete the old account and recreate it, because
stale saved settings caused the failure last time.

## Verify
- `openssl s_client -connect mail.xarxax.xyz:465 </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer`
  (CN=mail.xarxax.xyz, issuer Let's Encrypt). Same on 993.
- Port check from outside, with any VPN off (VPNs often block mail ports):
  `timeout 5 bash -c '</dev/tcp/mail.xarxax.xyz/465' && echo open`
- Send to Gmail, "Show original": SPF, DKIM, DMARC must all say PASS. Reply to test
  receiving. A new IP lands in spam at first.

## Migrating to another server
1. Copy `config/` and `data/` (mail) to the new host, clone this repo.
2. New IP: update the A record and request the PTR again (step 1).
3. Run the Traefik `bootstrap.sh` and `setup.sh`, wait for the cert, `./mail.sh up`.
DKIM keys live in `config/rspamd/dkim/` (gitignored), so copying `config/` keeps
the same DKIM record valid.

## Things that bit us
- Rootless port 25 needs the sysctl at 24 or lower, and a later sysctl.d file can override it.
- The firewall rule only exists after the command runs; editing the script is not enough.
- Porkbun API-based DNS management needs API access enabled on the domain and a key
  with the `dns` scope. Not needed with this stack.
- Server logs "You need at least one mail account" and exits: create the account first.

# In case of needing to migrate
```
# old VPS
cd ~/dockerms-repo && ./mail.sh down
podman unshare tar -C ~/dockerms-repo -czf /tmp/mail-backup.tgz data config
scp /tmp/mail-backup.tgz new-vps:/tmp/

# new VPS (after bootstrap.sh, setup.sh, and the repo is cloned)
podman unshare tar -C ~/dockerms-repo -xzf /tmp/mail-backup.tgz
cd ~/dockerms-repo && ./mail.sh up



```
