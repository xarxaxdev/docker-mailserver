# Mail server runbook (docker-mailserver, rootless podman, behind Traefik)

Everything in this repo is automated except the steps below, which live outside
the VPS (RackNerd panel, Porkbun API access) or need a secret typed by hand.

Stack: docker-mailserver (Postfix + Dovecot + Rspamd). TLS cert comes from
Traefik (Let's Encrypt, HTTP-01) and is exported by `traefik-certs-dumper` into the
`traefik_certs` volume. Mail clients: IMAP 993, SMTP 465, both SSL/TLS, username =
full address.

DNS is managed as code in the `dnscontrol_vps` repo (cloned to `~/dnssetup-repo`).
Do not edit records in the Porkbun UI: `dnsconfig.js` lists the whole zone and a
push deletes anything that is not in it.

## One-time manual steps, in this order

### 1. RackNerd: reverse DNS (PTR)
Client area > the VPS > Network > Reverse DNS > [Edit] on the **Main** IP >
`mail.xarxax.xyz`. Each IP has its own entry, and each VPS its own panel.
The A record for `mail` must point to the same IP (forward and reverse must match).
A new IP (migration or reinstall) needs this again.
Check: `doggo -x <ip> @1.1.1.1` must return `mail.xarxax.xyz.` (cached up to 5 min).

### 2. Porkbun: API access for dnscontrol
Domain details > enable **API ACCESS** for xarxax.xyz, and create an API key pair.
`setup.sh` asks for the keys once and stores them in `~/dnssetup-repo/.env`
(chmod 600, untracked). Without API access, `push` fails.

### 3. DNS records (dnscontrol)
Records: A for each host, `mail` A, MX, SPF, DMARC, `mail._domainkey` (DKIM),
SRV `_imaps`/`_submissions`, TLS-RPT. All defined in `~/dnssetup-repo/dnsconfig.js`.
```
cd ~/dnssetup-repo
./dns.sh preview     # read it: every deletion must be intended
./dns.sh push
```
The server IP is the single `VPS` variable in `dnsconfig.js`. The DKIM value comes
from `dkim.js`, generated from the mailserver (step 5), never typed by hand.
Check against Porkbun's own nameserver, not a cache:
`doggo TXT mail._domainkey.xarxax.xyz @curitiba.ns.porkbun.com`

### 4. VPS firewall and ports (already in Traefik `bootstrap.sh`, verify)
- `sysctl net.ipv4.ip_unprivileged_port_start` must be 24 or lower (rootless bind of 25).
- `sudo ufw allow 22,25,80,443,465,993/tcp`. Editing the script does not change a
  running firewall, so re-run it or run `ufw allow` by hand.

### 5. Certificate, account and DKIM
- `compose.yml` carries Traefik labels for `mail.xarxax.xyz`, so Traefik issues and
  renews the cert on its own once the container is up. The A record must already
  resolve. Check: `podman exec mailserver ls /certs/mail.xarxax.xyz` (cert.pem, key.pem).
  Let's Encrypt allows only 5 failed validations per hour per name, so fix DNS first.
- The container shuts down after 120 s without any account, so create them before `up`.
  This repo's setup script does it from two lists: `ACCOUNTS` are plain mailboxes,
  `LIMITED` (business@, consultant@) are normal mailboxes with a quota
  (`./mail.sh add-limited <addr> <size>`). By hand: `./mail.sh add-user <addr>`
  (prompts for the password).
- DKIM is generated once and never overwritten (do not use `--force`, it would
  invalidate the published key):
  ```
  ./mail.sh dkim                                            # generates if missing
  ./mail.sh dkim-js > ~/dnssetup-repo/dkim.js.tmp && mv ~/dnssetup-repo/dkim.js.tmp ~/dnssetup-repo/dkim.js
  cd ~/dnssetup-repo && ./dns.sh preview && ./dns.sh push
  ```
  `setup_mail` in Traefik `setup.sh` does the first two; the push stays manual.
- Aliases: `./mail.sh alias me@xarxax.xyz xarxax@xarxax.xyz`
  (and `postmaster@xarxax.xyz`, which the TLS-RPT record points to).

### 6. Mail client
Thunderbird: configure manually, no autoconfig. IMAP `mail.xarxax.xyz:993`, SMTP
`mail.xarxax.xyz:465`, SSL/TLS, normal password, username = **full address**.
If login fails after a server change, delete the old account, remove the saved
password (Settings > Privacy & Security > Saved Passwords) and recreate it.

## Verify
- `openssl s_client -connect mail.xarxax.xyz:465 </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer`
  (CN=mail.xarxax.xyz, issuer Let's Encrypt). Same on 993.
- Port check from outside, with any VPN off (VPNs often block mail ports):
  `timeout 5 bash -c '</dev/tcp/mail.xarxax.xyz/465' && echo open`
- Reverse DNS: `doggo -x <ip> @1.1.1.1` returns `mail.xarxax.xyz.`
- Send to Gmail, "Show original": SPF, DKIM, DMARC must all say PASS. Reply to test
  receiving. A new IP lands in spam at first.

## Backups (gitignored, not recoverable from git)
`config/` holds accounts and the DKIM **private** key, `data/` holds the mail.
Deleting this repo folder loses all of it, and a lost DKIM key means a new key and a
DNS push. Back both up, and copy them with `podman unshare tar` (rootless uid mapping).

## Migrating to another server
```
# old VPS
cd ~/dockerms-repo && ./mail.sh down
podman unshare tar -C ~/dockerms-repo -czf /tmp/mail-backup.tgz data config
scp /tmp/mail-backup.tgz new-vps:/tmp/

# new VPS (after bootstrap.sh, setup.sh, and the repo is cloned)
podman unshare tar -C ~/dockerms-repo -xzf /tmp/mail-backup.tgz
cd ~/dockerms-repo && ./mail.sh up
```
Then:
1. Set `VPS` in `~/dnssetup-repo/dnsconfig.js` to the new IP, `./dns.sh preview`, `push`.
   (The same IP also moves the blog, portfolio and headscale: have those running first.)
2. Set the reverse DNS for the new IP (step 1).
3. Wait for the cert (step 5), then run the Verify checks.
Copying `config/` keeps the same DKIM key, so the published record stays valid.

## Things that bit us
- Rootless port 25 needs the sysctl at 24 or lower, and a later sysctl.d file can override it.
- The firewall rule only exists after the command runs; editing the script is not enough.
- The `mail.sh` helper container must load `mailserver.env`; without it DKIM keys are
  generated for OpenDKIM instead of Rspamd and the DNS record never matches.
- The Rspamd files: `*.public.dns.txt` holds the plain TXT value, `*.public.txt` is the
  BIND zone format with quotes.
- `podman-compose` does not auto-enable profiles: the dnscontrol service needs
  `--profile tools` (done in `dns.sh`).
- dnscontrol without `NO_PURGE` deletes records that are not listed. Always preview.
- A duplicated `var VPS` in `dnsconfig.js` silently uses the last one.
- Server logs "You need at least one mail account" and exits: create the account first.
- `add-limited` used to also block sending (`<addr> REJECT` in `config/postfix-send-access.cf`).
  It no longer does, but an old line there still blocks that address: delete it and restart.
