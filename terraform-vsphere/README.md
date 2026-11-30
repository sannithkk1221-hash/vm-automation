# terraform-vsphere

Creates Linux and Windows VMs on VMware vSphere with Terraform and joins them to Active Directory
through an Ansible server. **Domain-join credentials never enter Terraform config, plan files or tfstate.**

---

## 1. The four machines

| Letter | Machine | Role |
|---|---|---|
| **A** | Your VDI | You work here. You only log in to B. |
| **B** | Terraform host | Terraform, `make`, `ssh` (and `sshpass` if you use password login) are installed. **You run every command here.** |
| **C** | Ansible server | Ansible is installed. Runs the domain-join playbook. Nothing is stored on it permanently. |
| **D** | vCenter / vSphere | Creates the VM by cloning a template. |
| **VM** | The new VM | Gets created on D, then joined to AD by C. |
| **DC** | Domain controller | Receives the join request from the VM. |

## 2. Flow chart

```mermaid
flowchart TD
    A["A: VDI<br/>you log in to B"] --> B0["B: source secrets.env<br/>secrets go into shell memory only"]
    B0 --> S1["STAGE 1: make init<br/>downloads vSphere provider"]
    S1 --> S2["STAGE 2: make plan<br/>reads tfvars + TF_VAR_* , asks D what exists<br/>writes tfplan"]
    S2 --> S3["STAGE 3: make apply<br/>runs terraform apply tfplan"]
    S3 --> S3a["3a: clone VM on D<br/>sysprep -> WORKGROUP<br/>state gets VM uuid + IP"]
    S3a --> S3b["3b: terraform_data.domain_join<br/>runs files/ansible_join.sh on B"]
    S3b --> S3c["3c: ssh B -> C<br/>playbook + vars piped over stdin"]
    S3c --> S3d["3d: on C: temp dir, bootstrap collections,<br/>ansible-playbook"]
    S3d --> S3e["3e: C -> VM over WinRM/SSH<br/>join domain + reboot"]
    S3e --> DC[("DC: computer object created")]
    S3e --> S4["STAGE 4: result<br/>terraform output vms"]
    S4 --> S5["STAGE 5: make destroy<br/>leave domain, then delete VM"]
```

```mermaid
sequenceDiagram
    participant B as B Terraform host
    participant D as D vCenter
    participant C as C Ansible server
    participant V as New VM
    participant DC as AD DC
    B->>D: clone template + sysprep (local admin pw, workgroup)
    D-->>B: VM uuid + IP (saved in tfstate)
    B->>C: ssh, stdin = IP, OS, playbook, vars, secrets
    C->>C: mktemp dir 0600, install collections if missing
    C->>V: WinRM 5986 / SSH 22, wait_for_connection
    V->>DC: join domain using DOMAIN_JOIN_* creds
    DC-->>V: computer account created
    V-->>C: reboot done
    C-->>B: exit code, temp dir deleted
```

ASCII version (if Mermaid does not render):

```
 A (VDI) --login--> B (Terraform host)
                      |  source secrets.env
                      |  make init / plan / apply
                      |------------- 443 --------------> D (vCenter): clone VM
                      |                                        |
                      |  ssh 22, stdin payload                 v
                      |------------------> C (Ansible) ---WinRM 5986 / SSH 22---> VM ---> DC (join)
                      <---- exit code ------
```

## 3. Stage-by-stage: command, input, output, hand-off

Run everything on **B**, from the repo root.

### Stage 0: one-time preparation (files only, no server changes)

| | |
|---|---|
| Command | `cp secrets.env.example secrets.env` then edit it. Edit `environments/<env>/terraform.tfvars` (vCenter, network, `ansible_server` block). Edit `environments/<env>/vms.auto.tfvars` (set `join_domain = true`, optional `ou_path`). |
| Input | Your values: vCenter details, Ansible server host/user, VM list. |
| Output | `secrets.env` (git-ignored), edited tfvars files. |
| Passed to | Stage 1 to 3 read the tfvars files. `secrets.env` is read in Stage 0b. |

### Stage 0b: load secrets into your shell (every new session)

| | |
|---|---|
| Command | `source secrets.env` |
| Input | `secrets.env` |
| Output | Environment variables in this shell only: `TF_VAR_vsphere_user`, `TF_VAR_vsphere_password`, `TF_VAR_windows_admin_password`, `DOMAIN_JOIN_USER`, `DOMAIN_JOIN_PASSWORD`, and `SSHPASS` (only if you use password login to C). |
| Passed to | Terraform reads the `TF_VAR_*` ones. `ansible_join.sh` reads `DOMAIN_JOIN_*` and `SSHPASS` directly. Child processes inherit them automatically. Nothing is written to disk. |

### Stage 1: initialise

| | |
|---|---|
| Command | `make init ENV=dev` (runs `terraform -chdir=environments/dev init`) |
| Input | `versions.tf`, `backend.tf`. Internet or registry mirror access from B. |
| Output | `environments/dev/.terraform/` (vSphere provider), `.terraform.lock.hcl` (commit this). |
| Passed to | Stage 2. |

### Stage 2: plan

| | |
|---|---|
| Command | `make plan ENV=dev` (runs `terraform plan -out=tfplan`) |
| Input | `terraform.tfvars`, `vms.auto.tfvars`, `TF_VAR_*` env vars. Network path B to D on 443. |
| Output | `environments/dev/tfplan` (the saved plan) and a printed list of what will be created. |
| Passed to | Stage 3 (`apply` uses this exact file). |
| Note | `tfplan` contains the vSphere password and the Windows local admin password. Do not share or commit it (it is git-ignored). **Domain-join credentials are not in it** because they are not Terraform variables. |

### Stage 3: apply (this is where everything happens)

Command: `make apply ENV=dev` (runs `terraform apply tfplan`). It runs these sub-steps in order.
Secrets must still be exported in this shell, because Stage 3b to 3d read them now.

**3a. Create the VM on D** (`vsphere_virtual_machine.this`)

| | |
|---|---|
| Input | `tfplan`; template name, CPU/RAM/disks, IP, DNS, gateway; local admin password. |
| Does | Clones the template, runs sysprep/customisation: sets computer name, local admin password, static IP, joins a **WORKGROUP** (no domain). Waits for VMware Tools to report an IP. |
| Output | VM exists in vCenter. Terraform records `uuid` and `default_ip_address` in tfstate. |
| Passed to | 3b gets the VM IP and uuid. |
| Needs | `wait_for_guest_net_timeout` greater than 0 (enforced when `join_domain = true`). |

**3b. Start the join** (`terraform_data.domain_join`, only if `join_domain = true`)

| | |
|---|---|
| Input (non-secret, from Terraform) | `ACTION`, `SSH_TARGET` (`user@host` of C), `SSH_KEY`, `PLAYBOOK_FILE`, `TARGET_IP`, `GUEST_TYPE`, `VARS_JSON` (`{action, vm_name, guest_type, domain, ou_path}`). |
| Input (secret, from your shell) | `DOMAIN_JOIN_USER`, `DOMAIN_JOIN_PASSWORD`, Windows admin password, `SSHPASS` if used. |
| Command run | `bash modules/vsphere-vm/files/ansible_join.sh` |
| Does | Checks the secrets exist, base64-encodes them, reads `files/domain_join.yml`. |
| Output | A 5-line payload (below) ready to send. |
| Passed to | 3c. |

**3c. Send to the Ansible server** (B to C)

| | |
|---|---|
| Command run | `ssh -T user@ansible-host "<remote script>"` (or `sshpass -e ssh ...` for password login) |
| Input | stdin, 5 lines: `1) VM IP  2) OS type  3) playbook (base64)  4) non-secret vars (JSON)  5) secrets (base64 JSON)` |
| Output | A live SSH session to C. |
| Passed to | 3d (C reads the 5 lines). |
| Needs | B to C on port 22. |

**3d. Prepare and run on C**

| | |
|---|---|
| Does | `mktemp -d` with permissions 0600. Writes `p.yml`, `v.json`, `s.json` there. For Windows: installs `microsoft.ad` + `ansible.windows` collections and `pywinrm` if missing. Runs `ansible-playbook p.yml -i "<VM IP>," -e @v.json -e @s.json`. |
| Output | Playbook run. Temp dir is deleted when the script exits (success or failure). |
| Passed to | 3e. |
| Needs | C to internet or mirror on first run only. |

**3e. Join the domain** (C to VM, playbook `files/domain_join.yml`)

| | |
|---|---|
| Input | VM IP, `domain`, `ou_path`, decoded domain-join creds, decoded local admin password. |
| Does | Waits until WinRM 5986 (Windows) or SSH 22 (Linux) answers, then Windows: `microsoft.ad.membership` joins `domain` and reboots. Linux: `realm join`. |
| Output | Computer account in AD (in `ou_path` if given). VM is domain-joined. Playbook exit code returns to B. |
| Passed to | Terraform: exit code 0 marks `terraform_data.domain_join` created. Non-zero marks it failed. |
| Needs | C to VM on 5986 or 22. VM to DC (DNS, Kerberos, LDAP). Windows template with a WinRM HTTPS listener. |

If the join fails, the VM stays and Terraform marks only `terraform_data.domain_join` as tainted. Fix the cause and re-run `make plan` and `make apply`. Only the join is retried and the playbook is idempotent.

### Stage 4: result

| | |
|---|---|
| Command | `terraform -chdir=environments/dev output vms` |
| Input | tfstate. |
| Output | Per VM: `ip`, `cpu`, `memory_mb`, `guest_type`, `domain_joined`, `uuid`. |

### Stage 5: destroy

| | |
|---|---|
| Command | `make destroy ENV=dev` (same secrets must be exported) |
| Does | Per VM: runs `ansible_join.sh` with `ACTION=leave` (best effort, never blocks), then deletes the VM from D. |
| Output | VM removed. Computer account may remain in AD, so check and clean up if needed. |
| Note | If `DOMAIN_JOIN_*` are not exported, the leave step is skipped and the VM is still destroyed. |

## 4. Where each secret lives

| Secret | Shell on B | `tfplan` | tfstate | Ansible server C | Over the wire |
|---|---|---|---|---|---|
| `DOMAIN_JOIN_USER/PASSWORD` | yes | **no** | **no** | temp dir during run only | SSH (encrypted) |
| `SSHPASS` | yes | no | no | no | SSH login |
| vSphere password | yes | yes | no | no | HTTPS to D |
| Windows local admin password | yes | yes | **yes** (sysprep requires it) | temp dir during run only | SSH, then WinRM |

Protect `tfplan` and tfstate: use a remote encrypted backend with access control, and delete old plan files. Old tfstate files and backups from before this change still contain the previous domain credentials, so rotate that password.

## 5. Network ports

| From | To | Port | Why |
|---|---|---|---|
| A | B | 22 or 3389 | You log in |
| B | D | 443 | Terraform talks to vCenter |
| B | C | 22 | Push the playbook and run it |
| C | VM | 5986 (Windows) or 22 (Linux) | Ansible connection |
| VM | DC | DNS 53, Kerberos 88, LDAP 389, SMB 445 and others | Domain join |
| C | PyPI / Galaxy | 443 | First run only, to install collections |

## 6. Prerequisites that cannot be automated

- B: Terraform >= 1.5, `make`, `ssh`; `sshpass` only for password login.
- C: Ansible already installed, and the SSH user can run `ansible-playbook`, `ansible-galaxy`, `pip3`.
- Windows template: VMware Tools, WinRM HTTPS listener (5986) that survives sysprep.
- Linux template: open-vm-tools + perl, an SSH user for C with passwordless sudo, an SSH key from C.
- DNS on the VM must point to the domain's DNS servers (`dns_servers` in tfvars).

## 7. Repository layout

    .
    ├── modules/vsphere-vm/
    │   ├── main.tf, variables.tf, outputs.tf, versions.tf   builds ONE VM + the domain_join resource
    │   └── files/
    │       ├── ansible_join.sh        runs on B, ships playbook + vars to C over SSH
    │       └── domain_join.yml        the playbook that runs on C against the VM
    ├── environments/{dev,test,prod}/
    │   ├── backend.tf                 where this env's state lives
    │   ├── providers.tf               vSphere connection
    │   ├── main.tf                    for_each over var.vms -> module
    │   ├── variables.tf               env defaults, ansible_server, vms map type
    │   ├── terraform.tfvars           env defaults + ansible_server (no secrets)
    │   ├── vms.auto.tfvars            THE FILE YOU EDIT: one entry per VM
    │   └── secrets.auto.tfvars.example
    ├── secrets.env.example            copy to secrets.env, then `source` it
    ├── Makefile                       init / plan / apply / destroy
    └── .gitignore

## 8. Add another VM

Add an entry to `environments/<env>/vms.auto.tfvars` (set `join_domain = true` for a domain join),
then run `make plan` and `make apply`. Nothing else changes.

## 8b. Choosing a free static IP (no DHCP)

Every VM needs `networks = [{ ipv4_address = "10.10.10.45" }]` in `vms.auto.tfvars`. Gateway, netmask (/24) and DNS come from the environment's `terraform.tfvars`. No tool can prove an address is free, so always confirm with your IPAM / network team, ideally reserve a range for automation.

**Easiest: the helper script (Windows PowerShell, run on B from the repo root)**

    powershell -ExecutionPolicy Bypass -File .\scripts\find-free-ip.ps1 -Env dev
    powershell -ExecutionPolicy Bypass -File .\scripts\find-free-ip.ps1 -Env prod -Count 10 -Start 50 -End 120

It skips the gateway, DNS servers and every IP already in `vms.auto.tfvars` / `portal.auto.tfvars.json`, then rejects addresses that answer ping, appear in the ARP table, or have a DNS PTR record, and prints what to paste.

**Manual one-liners**

    # PowerShell: ping sweep, prints addresses that do NOT answer
    20..250 | % { $ip="10.10.10.$_"; if(-not (Test-Connection $ip -Count 1 -Quiet)){ $ip } }
    # PowerShell: reverse DNS of one candidate (a name back means it is taken)
    Resolve-DnsName 10.10.10.45 -ErrorAction SilentlyContinue
    # Git Bash / Linux
    for i in $(seq 20 250); do ping -c1 -W1 10.10.10.$i >/dev/null 2>&1 || echo 10.10.10.$i; done
    # Already used by Terraform in this repo
    findstr /s /i "ipv4_address" environments\dev\*.tfvars environments\dev\*.json

**What vCenter says (PowerCLI, catches powered-on VMs with VMware Tools)**

    Get-VM | Select Name, @{N='IP';E={$_.Guest.IPAddress -join ','}} | Sort IP

Ping alone misses powered-off VMs and hosts that block ICMP. The vCenter list plus your IPAM is the reliable cross-check.

## 9. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `export DOMAIN_JOIN_USER and DOMAIN_JOIN_PASSWORD` | You forgot `source secrets.env` in this shell. |
| `No ssh key configured: export SSHPASS` | `ssh_private_key_file` not set and `SSHPASS` not exported. |
| SSH to C hangs or is refused | Port 22 from B to C blocked, or wrong `ansible_server.host/user`. |
| `wait_for_connection` times out | WinRM listener missing in template, firewall C to VM, or VM IP not reported (VMware Tools). |
| Join fails with DNS / "domain not found" | VM `dns_servers` do not resolve the AD domain. |
| Join fails with access denied | Join account lacks rights on the OU, or wrong OU path. |
| Collection install fails on C | C has no route to Galaxy/PyPI; install `microsoft.ad`, `ansible.windows`, `pywinrm` from an internal mirror once. |

## 10. General notes

- The vSphere provider talks to vCenter. A standalone ESXi host without vCenter has very limited support.
- Windows computer names are limited to 15 characters (enforced by validation).
- Commit `.terraform.lock.hcl`.
- Before a team uses this, switch `backend.tf` to a remote backend with locking.
