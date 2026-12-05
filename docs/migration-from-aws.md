# Move Hermes state from the old AWS box

One-time. The playbook does not do this: it configures a box, it does not
copy state between two live ones. Run these steps from a shell that can
reach both boxes.

## What moves and what stays

- `~/.hermes/` moves whole: sessions, memory, skills, cron state, the
  gateway user unit, the `.env` with the model keys.
- `/etc/hermes-dashboard/dashboard.env` moves by hand. It holds the
  dashboard login.
- Repos and build caches stay behind unless you want them.

## The rest of the switch

The playbook configures the box. It does not move state. Move each item
below by hand, from a shell that reaches both boxes.

```sh
# Secrets: the SOPS age key, the GnuPG keyring (security.txt signing
# key), the GitHub CLI login.
rsync -aAX ubuntu@100.126.205.11:.config/sops/ yornik@62.83.174.247:.config/sops/
rsync -aAX ubuntu@100.126.205.11:.gnupg/ yornik@62.83.174.247:.gnupg/
rsync -aAX ubuntu@100.126.205.11:.config/gh/ yornik@62.83.174.247:.config/gh/

# Cluster access: the kubeconfig (context sharkshere-persistent) and the
# argocd CLI, version-matched to the cluster.
rsync -aAX ubuntu@100.126.205.11:.kube/ yornik@62.83.174.247:.kube/
rsync -aAX ubuntu@100.126.205.11:.local/bin/argocd yornik@62.83.174.247:.local/bin/argocd

# Git repos: copy, without build output; or clone fresh instead.
for repo in sharkshere-gitops hermes-opentofu hce secure-file-share \
            smartlife-exporter jumpingsharks sharkshere-ansible \
            dirigera-grafana-dashboard; do
  rsync -aAX --exclude target --exclude .git/worktrees \
    "ubuntu@100.126.205.11:$repo/" "yornik@62.83.174.247:$repo/"
done

# The personal-context archive: the yornik-personal-context skill reads
# it from this path.
rsync -aAX ubuntu@100.126.205.11:claude-memory-2026-11-18.zip yornik@62.83.174.247:
rsync -aAX ubuntu@100.126.205.11:claude-memory-2026-11-18/ yornik@62.83.174.247:claude-memory-2026-11-18/
```

## Optional state

- Postgres dev databases (`sfs`): dump with `pg_dump` and restore. Or
  skip them; they hold test data.
- Rust toolchain: run `rustup` on the new box. Or copy `~/.rustup` and
  `~/.cargo`.

## After the switch

Remove the migration key from the box:

```sh
ssh yornik@62.83.174.247 "sed -i '/hermes-migration/d' ~/.ssh/authorized_keys"
```

Keep the key of your own machine.

## Steps

1. Stop the gateway on the old box. `state.db` must be consistent before
   the copy:

   ```sh
   ssh ubuntu@100.126.205.11 'systemctl --user stop hermes-gateway'
   ```

2. Copy the state:

   ```sh
   rsync -aAX --numeric-ids ubuntu@100.126.205.11:.hermes/ \
     yornik@62.83.174.247:.hermes/
   rsync -aAX ubuntu@100.126.205.11:/etc/hermes-dashboard/dashboard.env \
     yornik@62.83.174.247:/tmp/dashboard.env
   ssh yornik@62.83.174.247 'sudo install -m 600 -o root -g root /tmp/dashboard.env /etc/hermes-dashboard/dashboard.env'
   ```

3. Start the gateway on the new box and watch it reconnect to the chat
   platforms:

   ```sh
   ssh yornik@62.83.174.247 'systemctl --user start hermes-gateway'
   ssh yornik@62.83.174.247 'journalctl --user -u hermes-gateway -f'
   ```

## The tailnet name

The dashboard URL follows the node name. To keep
`hermes.<tailnet>.ts.net`, remove the old node from the Tailscale admin
console first, then name the new node `hermes` and run
`sudo hermes-dashboard-setup` once. Otherwise Tailscale renames the new
node and the URL changes with it.

## After the soak

Keep the old box for a week. Then remove its node from the tailnet and
tear the AWS side down with the repo that built it:

```sh
cd hermes-opentofu && tofu destroy
```
