environment = "test"

vsphere_server       = "vcenter-test.example.local"
allow_unverified_ssl = true

datacenter = "DC-Pune"
cluster    = "Test-Cluster"
datastore  = "test-datastore-01"
network    = "VLAN-Test"

linux_template   = "tmpl-ubuntu-2204"
windows_template = "tmpl-win2022"
folder           = "Test"

ipv4_gateway = "10.20.10.1"
dns_servers  = ["10.20.10.10", "10.20.10.11"]
domain       = "test.example.local"

# Ansible server used for AD domain join (no secrets in here)
ansible_server = {
  host                 = "ansible01.example.local"
  user                 = "tf-ansible"
  # Key auth:      set ssh_private_key_file.
  # Password auth:  omit it and `export SSHPASS=...` in the shell (never put the password here).
  ssh_private_key_file = "~/.ssh/id_ed25519_ansible"
}
