# Move Hermes state from the old AWS box

One-time. `scripts/migrate-from-aws.sh` does the move. This page explains
what it copies and why the order matters. Run the script from a shell that
reaches both boxes with your own ssh keys. Run it AFTER the playbook has
configured the new box.

```sh
scripts/migrate-from-aws.sh --dry-run   # see the plan, touch nothing
scripts/migrate-from-aws.sh              # do the move
```

## What moves

| Item | Why |
|---|---|
| `~/.hermes/` | Sessions, memory, skills, cron state, the `.env` with the model keys |
| `~/.config/systemd/user/` | The `hermes-gateway` user unit |
| `/etc/hermes-dashboard/dashboard.env` | The dashboard login |
| `~/.config/sops/` | The SOPS age key: decrypts the cluster secrets |
| `~/.gnupg/` | The security.txt signing key |
| `~/.config/gh/` | The GitHub CLI login |
| `~/.kube/` and `~/.local/bin/argocd` | Cluster access, context `sharkshere-persistent` |
| The git repos | Working copies, without build output |
| The personal-context archive | The `yornik-personal-context` skill reads it from disk |

## Why the order matters

1. The script stops the old gateway first. `state.db` must be consistent
   before the copy.
2. The script starts the new gateway last. The chat platforms reconnect
   within a minute. This chat can go quiet for that minute.

## Optional state, by hand

- Postgres dev databases (`sfs`): dump with `pg_dump` and restore. Or skip
  them; they hold test data.
- Rust toolchain: run `rustup` on the new box. Or copy `~/.rustup` and
  `~/.cargo`.

## The tailnet name

The dashboard URL follows the node name. To keep `hermes.<tailnet>.ts.net`,
remove the old node from the Tailscale admin console first, then name the
new node `hermes`. Otherwise Tailscale renames the new node and the URL
changes with it.

## After the switch

Remove the migration key from the box:

```sh
ssh yornik@62.83.174.247 "sed -i '/hermes-migration/d' ~/.ssh/authorized_keys"
```

Keep the key of your own machine.

## After the soak

Keep the old box for a week. Then tear the AWS side down with the repo
that built it:

```sh
cd hermes-opentofu && tofu destroy
```
