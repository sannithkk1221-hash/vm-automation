# Request portal (real, runs on the Terraform host B)

A browser form that really creates the VM: **form -> approval -> terraform init/plan/apply -> Ansible domain join -> IP, username, domain status**.
Backend is PowerShell 5.1 (already on Windows). No Python, Node or other install needed.

## Requirements on B
- `terraform.exe` in PATH.
- Git for Windows (provides `bash` and `ssh`, used by the domain-join step). Put `bash` in PATH.
- Key-based SSH to the Ansible server: set `ssh_private_key_file` in `terraform-vsphere/environments/<env>/terraform.tfvars` (password login needs `sshpass`, which Windows does not have).
- Everything from `terraform-vsphere/README.md` section 6 (templates, Ansible server, network).

## Start
1. Double-click `start-portal.cmd` (or `powershell -ExecutionPolicy Bypass -File .\start-portal.ps1`).
2. Enter the secrets when asked: vSphere user/password, Windows local admin password, domain-join account/password. They live in this process's memory only. Variables you already set in your environment are not asked again.
3. Open http://localhost:8080/ in a browser on B (for example from your VDI session on B).

## What happens
| Step | Where | What |
|---|---|---|
| Pick IP | browser | Type a static IP, or click **Find free IPs**. The portal runs `terraform-vsphere/scripts/find-free-ip.ps1` (ping, ARP, DNS, Terraform files, other pending requests) and shows clickable candidates. |
| Submit | browser -> `server.ps1` | Server validates (IP format, in the environment subnet, not already used, not reserved by another pending request) and the form and stores `data/REQ.../request.json`. Requested-for user = the Windows user running the portal. |
| Approve | browser | Click Approve (you act as manager). Reject creates nothing. |
| Fulfil | `run-job.ps1` | Adds the VM to `terraform-vsphere/environments/<env>/portal.auto.tfvars.json`, then runs `terraform init`, `plan -out=tfplan`, `apply tfplan` for that environment. The log streams to the page. |
| Join | Terraform + Ansible | Same as the CLI flow: `ansible_join.sh` -> Ansible server -> playbook -> VM joins the domain. |
| Result | page | IP and UUID from `terraform output`, username, domain, joined status. Failed join: **Retry** re-runs only what is missing. |

## Using it manually as well
Nothing is locked to the portal. VMs the portal creates are normal Terraform resources in the same state.
- Manual VMs: keep editing `environments/<env>/vms.auto.tfvars`. Portal VMs live in `portal.auto.tfvars.json` and are merged with them.
- Run Terraform by hand (no `make` needed on Windows):
  `terraform -chdir=environments\dev plan` then `apply`. Set the same secrets in your shell first (`terraform-vsphere/secrets.env.example` lists them; use `$env:NAME='value'` in PowerShell).
- Any apply, manual or portal, applies everything in that environment.

## Limits (this is a demo-grade portal)
- Listens on localhost only, no login. Anyone who can open the page on B can approve requests.
- One fulfilment at a time (a second approve is refused until the first finishes). If the portal is killed mid-run, delete `data\REQ...\status.txt`.
- The IP is static and you choose it (no DHCP). Free-IP scanning is a best-effort check, confirm with your network team. Subnet is taken from `ipv4_gateway` in `terraform.tfvars` and assumed /24; scan range defaults to .20-.250 (edit `-Start/-End` defaults in `find-free-ip.ps1`).
- No decommission button: delete the entry from `portal.auto.tfvars.json` and apply.
- Secrets are only in the memory of the running portal; stop it and they are gone.
