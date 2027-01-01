<div align="center">

# Hermes on any VPS, in one `ansible-playbook`

**Config-as-code for an always-on [Hermes Agent](https://github.com/NousResearch/hermes-agent) box:<br/>netplan, SSH hardening, zram, Tailscale, the gateway service and the tailnet dashboard.**

![Ansible](https://img.shields.io/badge/ansible--core-%E2%88%92%202.16-EE0000)
![Ubuntu](https://img.shields.io/badge/Ubuntu-26.04%20LTS-E95420)
![License](https://img.shields.io/github/license/Yornik/hermes-ansible)

[Quick start](#quick-start) ·
[Roles](#roles) ·
[Secrets](#secrets) ·
[Security model](#security-model) ·
[Provisioning vs configuration](#provisioning-vs-configuration)

</div>

---

## Why this repo exists

`hermes-opentofu` builds the Hermes box on AWS. One `tofu apply` provisions the instance and feeds cloud-init user data. The netcup SCP API cannot create servers, and netcup images take no user data. So provisioning stays a manual reinstall in the SCP panel.

Configuration is a different story. Every manual step from the netcup install now lives here as code. The code covers the netplan file, the SSH policy, zram, Tailscale, the Hermes gateway service and the dashboard. Two typos in the hand-typed netplan cost an evening. This repo removes that failure mode. Run the playbook from your WSL. Run it again any time. It converges.

## What you get

| | |
|---|---|
| **Netplan, written and verified** | The exact static config for the box: IPv4, IPv6, both default routes, netcup resolvers. The playbook validates the file, applies it, then pings through it. A broken config fails the run loudly. No more VNC console surgery. |
| **SSH that rejects passwords** | A drop-in sets `PasswordAuthentication no` and `KbdInteractiveAuthentication no`. The playbook validates with `sshd -t` and reloads only when the file changes. Key auth keeps working throughout. |
| **Compressed swap in RAM** | `zram-tools` with zstd at 50% of RAM, priority above the installer's swap file. An 8 GB box gets 3.6 GB of swap that never touches the disk. |
| **Tailscale, joined or ready** | Installed from the official repo. Joined at run time when you pass an auth key; otherwise installed and waiting for one `tailscale up`. |
| **Hermes Agent + gateway service** | Official installer, non-interactive, for the configured user. The gateway runs as a systemd user service with lingering enabled, so it survives reboots and logouts. |
| **Dashboard on your tailnet** | `tailscale serve` publishes the built-in web dashboard on the node's `ts.net` name over HTTPS, behind the Hermes login. Tailscale terminates TLS and renews the certificate by itself. No reverse proxy runs on the box, and no public inbound port opens. |
| **Uptime Kuma on your tailnet** | Docker runs the status page on loopback only, and `uptime-kuma-exporter` exposes its metrics on the tailnet over plain HTTP with config in `/etc/uptime-kuma/exporter.env`. A second tailscale identity serves the UI at `https://kuma.hedgehog-wage.ts.net`. Tailscale terminates TLS and renews the certificate by itself. It watches the public domains of the cluster from outside the cluster. |
| **Camofox browser on loopback** | Docker runs `ghcr.io/jo-inc/camofox-browser` on `127.0.0.1:9377` only, with a generated `CAMOFOX_API_KEY` in `/etc/camofox/env` mirrored to `~/.hermes/.env` and telemetry disabled. |

## Roles

| Role | What it does |
|---|---|
| `common` | Base packages, Google Cloud CLI, zram swap, unattended-upgrades auto-reboot policy |
| `network` | Static netplan for the box, validated, applied and ping-verified |
| `ssh_hardening` | Password and keyboard-interactive login off; pubkey only |
| `tailscale` | Official apt repo, package, optional join with an auth key |
| `hermes` | Hermes install, Antigravity CLI (`agy`), gateway user service, linger, dashboard, tailscale serve |
| `docker` | Docker Engine from the official repository |
| `uptime_kuma` | Uptime Kuma container on loopback, its `uptime-kuma-exporter` container on the tailnet, and the kuma tailscale identity serving the UI over TLS |
| `camofox` | Camofox headless browser container on loopback, generated API key in `/etc/camofox/env`, and `CAMOFOX_URL` / `CAMOFOX_API_KEY` wired into Hermes `.env` |

## Prerequisites

- WSL (or any Linux) with `ansible-core` 2.16 or newer: `pipx install ansible-core`.
- An SSH **public** key of the machine you run from, already in the `authorized_keys` file of the box user.
- `sudo` rights on the box: passwordless (`/etc/sudoers.d/...`) or run with `--ask-become-pass`.
- Optional, for the tailnet features: a [Tailscale](https://tailscale.com) account with **MagicDNS** and **HTTPS certificates** enabled.

## Quick start

```sh
# 1. Point the inventory at your box (already set for the netcup VPS)
$EDITOR inventory/hosts.ini group_vars/all.yml

# 2. Check what would change
ansible-playbook playbooks/site.yml --check --diff

# 3. Run it
ansible-playbook playbooks/site.yml
```

The first run on a fresh box changes a lot. Later runs are quiet. `--check --diff` first is the house rule.

## Secrets

The Tailscale auth key does not go into git. Two supported flows.

Environment variable, for a one-off join:

```sh
TAILSCALE_AUTHKEY=tskey-auth-... ansible-playbook playbooks/site.yml
```

Vault file, for a repeatable run:

```sh
ansible-vault create inventory/group_vars/tailscale-vault.yml
# inside it:
# tailscale_authkey: tskey-auth-xxxxx
ansible-playbook playbooks/site.yml --ask-vault-pass
```

With no key the join is skipped. Do it by hand:

```sh
sudo tailscale up --ssh --hostname=hermes
```

The key reaches the box through a root-only file on tmpfs. The playbook deletes that file right after the join. The key does not appear on the ansible command line or in process listings.

## Security model

- SSH accepts public keys only. Both `PasswordAuthentication` and `KbdInteractiveAuthentication` are off.
- The dashboard binds to loopback. Caddy publishes it on the tailnet only, behind the Hermes login. No public port serves it.
- Hermes makes outbound connections only: to the model provider and to the chat platforms.
- The playbook writes no password or key into any world-readable file.

## Provisioning vs configuration

| | `hermes-opentofu` | `hermes-ansible` |
|---|---|---|
| Creates the machine | Yes, on AWS (`tofu apply`) | No (netcup SCP API cannot create servers) |
| First-boot injection | cloud-init user data | None available from netcup |
| Configures the OS | During first boot only | Any time, converging |
| Target | AWS EC2, Ubuntu 26.04 | Any SSH-reachable Ubuntu 26.04 box |

Provision a netcup box with the image reinstall in the SCP panel. Then let this repo own everything above the kernel. See [docs/migration-from-aws.md](docs/migration-from-aws.md) for moving Hermes state from the old AWS box.

## Repository layout

```
inventory/hosts.ini        # the netcup VPS
inventory/group_vars/all.yml  # addresses, routes, resolvers, user
playbooks/site.yml         # everything, in order
scripts/migrate-from-aws.sh # one-time state move, see docs
roles/                     # common, network, ssh_hardening, tailscale, hermes
docs/migration-from-aws.md # one-time state move from the old box
```
