# VM automation bundle

| Folder | What it is | Needed for production use? |
|---|---|---|
| `terraform-vsphere/` | Terraform (vSphere VM creation), the Ansible domain-join playbook and script (`modules/vsphere-vm/files/`), and `scripts/find-free-ip.ps1` to find free static IPs. Start with its `README.md`. | Yes |
| `portal/` | Real request portal: HTML form + PowerShell backend that runs the Terraform above on Windows. Start with its `README.md`. | Optional. Terraform works without it. |
| `demo-itsm/` | Simulated-only HTML demo (fake output, no backend). | No. |
