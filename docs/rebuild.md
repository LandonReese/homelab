# Rebuild runbook (disaster recovery)

Use this when a server's disk has been wiped or replaced. You need:

- this repo, cloned anywhere
- the latest **secrets bundle** `homelab-secrets-YYYYMMDD.tar.gpg` and its passphrase (see [secrets.md](secrets.md))
- your data backups, if the data disks were lost too

Each script only changes what's missing, so re-running one after a failure is safe.

## 0. Before disaster: keep the bundle current

Run this from your desktop whenever a secret changes (new tunnel, new OAuth client…):

```bash
./scripts/backup-secrets.sh          # writes ~/homelab-backups/homelab-secrets-<date>.tar.gpg
```

Copy the file off the servers: a password manager attachment, USB stick, or cloud drive.

## 1. Install Arch (manual, ~15 min per box)

Use the standard `archinstall` with:

- disk: `/boot` 1 G (vfat), `/` 32 G or more (ext4), the rest `/home` (ext4). On server1, `/home` is the separate 466 G disk.
- user **`landon`** in group `wheel`, with sudo enabled
- packages: `networkmanager openssh git sudo`; enable `NetworkManager` and `sshd`
- network: DHCP is fine for now; step 3 sets the static IP

Then copy your SSH key to it from the desktop: `ssh-copy-id landon@<dhcp-ip>`.

## 2. Get the repo and secrets onto the server

```bash
git clone https://github.com/LandonReese/homelab.git ~/homelab
# from the desktop: scp homelab-secrets-*.tar.gpg server1:/tmp/
cd /dev/shm && gpg -d /tmp/homelab-secrets-*.tar.gpg | tar -xf -   # -> /dev/shm/homelab-secrets (RAM only)
```

The admin user also needs a GitHub SSH key (`ssh-keygen` + add it at github.com/settings/keys,
or `gh auth login`) to clone the private app repos.

## 3. Host setup (each server; server1 first)

```bash
cd ~/homelab
sudo ./hosts/setup-host.sh server1 /dev/shm/homelab-secrets --apply-network   # on server1
sudo ./hosts/setup-host.sh server2 /dev/shm/homelab-secrets --apply-network   # on server2
```

Run `--apply-network` from the console, or be ready to reconnect at the new IP. The script
installs packages, zram, docker, the static IP, k3s (pinned), the Flux CLI, Tailscale (prints a
login URL), cloudflared, Jellyfin, the media uploader and csgo-hub. It ends with a list of
anything it skipped.

## 4. Cluster bootstrap (server1, as `landon`)

```bash
./scripts/bootstrap-cluster.sh /dev/shm/homelab-secrets
```

This restores the cluster Secrets, installs Flux from `clusters/my-homelab/flux-system`, and
waits for Flux to apply `infrastructure/` and `apps/`. It then applies communication-hub from its repo.

## 5. Restore data

There is no automated backup yet, so restore whatever copies you have:

- media → `/home/landon/homelab/media` on server1
- communication-hub Postgres: `kubectl -n communication-hub exec -i postgres-0 -- psql -U <user> <db> < dump.sql`
- csgo-hub Postgres (docker on server2): `docker compose exec -T postgres psql -U csgohub csgohub < dump.sql`

## 6. Verify and clean up

```bash
./scripts/check-state.sh      # from the desktop; expect 0 FAIL
rm -rf /dev/shm/homelab-secrets /tmp/homelab-secrets-*.tar.gpg   # on each server
```

### After the rebuild

- Headlamp token: `kubectl -n headlamp get secret headlamp-admin-token -o jsonpath='{.data.token}' | base64 -d`
- Filebrowser: user `admin`; the password is printed once in `kubectl -n filebrowser logs deploy/filebrowser`
- Tailscale: the old `home`/`cluster`/`files` machines may linger in the admin console. Delete them so the new ones get the same names.
