#!/usr/bin/env bash
# Called by Terraform (local-exec) on the Terraform host. Pushes the playbook + vars to the
# Ansible server over SSH and runs it there. Secrets are read from THIS shell's environment
# (never Terraform variables/state) and sent over the encrypted SSH stdin only.
#
# Inputs from Terraform (non-secret): ACTION SSH_TARGET SSH_KEY PLAYBOOK_FILE TARGET_IP GUEST_TYPE VARS_JSON
# Inputs from your shell (secret):    DOMAIN_JOIN_USER DOMAIN_JOIN_PASSWORD
#                                     SSHPASS (only when no ssh key is configured)
#                                     WINDOWS_ADMIN_PASSWORD (or ADMIN_PW from Terraform at create time)
set -euo pipefail

b64() { printf '%s' "$1" | base64 | tr -d '\n'; }

DU="${DOMAIN_JOIN_USER:-}"
DP="${DOMAIN_JOIN_PASSWORD:-}"
LA="${ADMIN_PW:-${WINDOWS_ADMIN_PASSWORD:-${TF_VAR_windows_admin_password:-}}}"

if [ -z "$DU" ] || [ -z "$DP" ]; then
  if [ "$ACTION" = "leave" ]; then echo "DOMAIN_JOIN_* not exported; skipping domain leave."; exit 0; fi
  echo "ERROR: export DOMAIN_JOIN_USER and DOMAIN_JOIN_PASSWORD before running terraform." >&2; exit 1
fi
if [ "$GUEST_TYPE" = "windows" ] && [ -z "$LA" ]; then
  echo "ERROR: Windows local admin password not available (WINDOWS_ADMIN_PASSWORD)." >&2; exit 1
fi
if [ -z "$SSH_KEY" ]; then
  : "${SSHPASS:?No ssh key configured: export SSHPASS=<password of the Ansible server user>}"
  command -v sshpass >/dev/null || { echo "ERROR: sshpass is required for password auth." >&2; exit 1; }
  SSH=(sshpass -e ssh -T -o PreferredAuthentications=password -o PubkeyAuthentication=no -o StrictHostKeyChecking=accept-new)
else
  SSH=(ssh -T -i "$SSH_KEY" -o BatchMode=yes -o StrictHostKeyChecking=accept-new)
fi

PB="$(base64 < "$PLAYBOOK_FILE" | tr -d '\n')"
SEC="$(printf '{"du_b64":"%s","dp_b64":"%s","la_b64":"%s"}' "$(b64 "$DU")" "$(b64 "$DP")" "$(b64 "$LA")")"

# Runs on the Ansible server. Reads 5 lines from stdin; keeps everything in a 0600 temp dir.
read -r -d '' REMOTE <<'REMOTE_EOF' || true
set -e
umask 077
read -r IP; read -r GT; read -r PB; read -r VARS; read -r SEC
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
printf '%s' "$PB" | base64 -d > "$D/p.yml"
printf '%s' "$VARS" > "$D/v.json"
printf '%s' "$SEC"  > "$D/s.json"
# self-bootstrap: Windows needs the microsoft.ad collection and pywinrm on the Ansible server
if [ "$GT" = "windows" ]; then
  ansible-galaxy collection list 2>/dev/null | grep -q '^microsoft.ad ' || ansible-galaxy collection install microsoft.ad ansible.windows
  python3 -c 'import winrm' 2>/dev/null || pip3 install --user pywinrm
fi
ANSIBLE_HOST_KEY_CHECKING=False ANSIBLE_RETRY_FILES_ENABLED=False \
  ansible-playbook "$D/p.yml" -i "$IP," -e "@$D/v.json" -e "@$D/s.json"
REMOTE_EOF

printf '%s\n%s\n%s\n%s\n%s\n' "$TARGET_IP" "$GUEST_TYPE" "$PB" "$VARS_JSON" "$SEC" \
  | "${SSH[@]}" "$SSH_TARGET" "$REMOTE"
