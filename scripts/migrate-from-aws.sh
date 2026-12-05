#!/bin/bash
# migrate-from-aws: move Hermes state from the old AWS box to the new box.
# Run AFTER the playbook has configured the new box.
# Run from a shell that reaches both boxes with your own ssh keys.
# The copies run on the old box: rsync cannot relay between two remote
# hosts. The old box needs the migration key in ~/.ssh/migration_netcup,
# and the new box needs that key listed.
#
#   scripts/migrate-from-aws.sh --dry-run   plan only, no changes
#   scripts/migrate-from-aws.sh             do the move
set -euo pipefail

OLD_BOX="${OLD_BOX:-ubuntu@18.159.196.136}"
NEW_BOX="${NEW_BOX:-yornik@62.83.174.247}"

DRYRUN=0
DRY_FLAG=""
if [ "${1:-}" = "--dry-run" ]; then
  DRYRUN=1
  DRY_FLAG="-n"
  echo "dry run: no file is changed and no service is touched"
fi

RSYNC_RSH='ssh -i ~/.ssh/migration_netcup -o BatchMode=yes'

step() { echo; echo "== $* =="; }

step "pre-flight"
ssh -o BatchMode=yes "$OLD_BOX" true
ssh -o BatchMode=yes "$NEW_BOX" true
ssh -o BatchMode=yes "$NEW_BOX" 'bash -lc "command -v hermes" >/dev/null' \
  || { echo "hermes is not on the new box. Run the playbook first." >&2; exit 1; }
ssh "$OLD_BOX" "ssh -i ~/.ssh/migration_netcup -o BatchMode=yes $NEW_BOX true" \
  || { echo "the old box cannot reach the new box with the migration key." >&2; exit 1; }

step "stop the old gateway: state.db must be consistent first"
if [ "$DRYRUN" -eq 0 ]; then
  ssh "$OLD_BOX" 'XDG_RUNTIME_DIR=/run/user/$(id -u) systemctl --user stop hermes-gateway || true'
fi

step "core state: ~/.hermes"
ssh "$OLD_BOX" "rsync -aAX --numeric-ids $DRY_FLAG -e '$RSYNC_RSH' .hermes/ $NEW_BOX:.hermes/"

step "gateway user unit: ~/.config/systemd/user"
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' .config/systemd/user/ $NEW_BOX:.config/systemd/user/"

step "dashboard login: /etc/hermes-dashboard/dashboard.env"
if [ "$DRYRUN" -eq 0 ]; then
  TMP=$(mktemp)
  ssh "$OLD_BOX" 'sudo cat /etc/hermes-dashboard/dashboard.env' > "$TMP"
  ssh "$NEW_BOX" 'cat > /tmp/dashboard.env && sudo install -m 600 -o root -g root /tmp/dashboard.env /etc/hermes-dashboard/dashboard.env && rm /tmp/dashboard.env' < "$TMP"
  rm -f "$TMP"
else
  echo "would relay /etc/hermes-dashboard/dashboard.env through this machine"
fi

step "secrets: sops age key, gpg keyring, github cli"
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' .config/sops/ $NEW_BOX:.config/sops/"
if [ "$DRYRUN" -eq 0 ]; then
  ssh "$OLD_BOX" 'gpgconf --kill all 2>/dev/null || true'
fi
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' .gnupg/ $NEW_BOX:.gnupg/"
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' .config/gh/ $NEW_BOX:.config/gh/"

step "cluster access: kubeconfig and the argocd cli"
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' .kube/ $NEW_BOX:.kube/"
ssh "$NEW_BOX" 'mkdir -p ~/.local/bin'
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' .local/bin/argocd $NEW_BOX:.local/bin/argocd"

step "git repos, without build output"
for repo in sharkshere-gitops hermes-opentofu hce secure-file-share \
            smartlife-exporter jumpingsharks sharkshere-ansible \
            dirigera-grafana-dashboard; do
  ssh "$OLD_BOX" "rsync -aAX --exclude target --exclude .git/worktrees $DRY_FLAG -e '$RSYNC_RSH' $repo/ $NEW_BOX:$repo/"
done

step "personal-context archive"
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' claude-memory-2026-11-18.zip $NEW_BOX:"
ssh "$OLD_BOX" "rsync -aAX $DRY_FLAG -e '$RSYNC_RSH' claude-memory-2026-11-18/ $NEW_BOX:claude-memory-2026-11-18/"

step "start the new gateway"
if [ "$DRYRUN" -eq 0 ]; then
  ssh "$NEW_BOX" 'XDG_RUNTIME_DIR=/run/user/$(id -u) systemctl --user daemon-reload && XDG_RUNTIME_DIR=/run/user/$(id -u) systemctl --user enable --now hermes-gateway'
  ssh "$NEW_BOX" 'XDG_RUNTIME_DIR=/run/user/$(id -u) systemctl --user is-active hermes-gateway >/dev/null && echo "gateway is up"'
fi

echo
echo "Done. The chat platforms reconnect within a minute."
echo "This chat may go quiet while the gateway moves."
echo "By hand next:"
echo "  ssh $NEW_BOX \"sed -i '/hermes-migration/d' ~/.ssh/authorized_keys\""
echo "  after a week: cd hermes-opentofu && tofu destroy"
