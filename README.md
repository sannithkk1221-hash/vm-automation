# Jenkins -> Terraform -> Ansible "Hello World"

Flow: Jenkins (agent `njdc-windows`) runs Terraform -> Terraform SSHes into the
Ansible server (null_resource + provisioners) -> copies `ansible/` files ->
runs `ansible-playbook hello.yml`.

## Prerequisites
**On the Windows agent (njdc-windows):** Terraform installed and in PATH; network access to the Ansible server on port 22.
**On the Ansible server:** Ansible installed; an SSH user whose public key is in `~/.ssh/authorized_keys`.
**In Jenkins:** Credential of kind *Username with password*, ID `ansible-server-userpass`
(SSH login of the Ansible server). Agent must have label `njdc-windows`.
**sshd on Ansible server:** `PasswordAuthentication yes` in /etc/ssh/sshd_config (then restart sshd).

## Setup
1. Push this folder to a Git repo.
2. Create a Pipeline job (Pipeline script from SCM) pointing at the repo.
3. Build with Parameters: set ANSIBLE_HOST, action = apply.

## Local test (on the agent)
    cd terraform
    copy terraform.tfvars.example terraform.tfvars   (edit values)
    terraform init
    terraform apply

## Expected output
    TASK [Say hello] ... "msg": "Hello World from Ansible!"

## Notes
- `timestamp()` trigger makes it re-run on every apply (test only).
- `destroy` does nothing remote (null_resource); it just clears state.
- No remote state backend is configured; the workspace state is local to the agent workspace.

- Key-based auth is also supported: set `ssh_private_key_path` and leave `ssh_password` empty.
- If the password contains `%`, `!`, `^` or `&`, cmd.exe may mangle it; use a simpler password for the test.
