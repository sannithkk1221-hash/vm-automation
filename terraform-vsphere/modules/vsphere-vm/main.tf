# ---------- lookups ----------
data "vsphere_datacenter" "dc" {
  name = var.datacenter
}

data "vsphere_compute_cluster" "cluster" {
  name          = var.cluster
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_resource_pool" "pool" {
  count         = var.resource_pool == null ? 0 : 1
  name          = var.resource_pool
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_datastore" "ds" {
  name          = var.datastore
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_network" "nic" {
  for_each      = { for i, n in var.networks : tostring(i) => n.network }
  name          = each.value
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_virtual_machine" "template" {
  name          = var.template
  datacenter_id = data.vsphere_datacenter.dc.id
}

locals {
  is_windows = var.guest_type == "windows"
  nics       = { for i, n in var.networks : tostring(i) => n }
  tmpl       = data.vsphere_virtual_machine.template

  resource_pool_id = (
    var.resource_pool == null
    ? data.vsphere_compute_cluster.cluster.resource_pool_id
    : data.vsphere_resource_pool.pool[0].id
  )
}

# ---------- VM ----------
resource "vsphere_virtual_machine" "this" {
  name             = var.name
  annotation       = var.annotation
  folder           = var.folder
  resource_pool_id = local.resource_pool_id
  datastore_id     = data.vsphere_datastore.ds.id

  num_cpus               = var.num_cpus
  memory                 = var.memory_mb
  cpu_hot_add_enabled    = var.cpu_hot_add
  memory_hot_add_enabled = var.mem_hot_add

  guest_id  = local.tmpl.guest_id
  firmware  = local.tmpl.firmware
  scsi_type = local.tmpl.scsi_type

  wait_for_guest_net_timeout = var.wait_for_guest_net_timeout

  dynamic "network_interface" {
    for_each = local.nics
    content {
      network_id   = data.vsphere_network.nic[network_interface.key].id
      adapter_type = local.tmpl.network_interface_types[0]
    }
  }

  disk {
    label            = "disk0"
    unit_number      = 0
    size             = var.os_disk_size_gb == null ? local.tmpl.disks[0].size : max(var.os_disk_size_gb, local.tmpl.disks[0].size)
    thin_provisioned = local.tmpl.disks[0].thin_provisioned
    eagerly_scrub    = local.tmpl.disks[0].eagerly_scrub
  }

  dynamic "disk" {
    for_each = { for d in var.additional_disks : d.label => d }
    content {
      label            = disk.value.label
      unit_number      = disk.value.unit_number
      size             = disk.value.size_gb
      thin_provisioned = disk.value.thin_provisioned
      keep_on_remove   = disk.value.keep_on_remove
    }
  }

  clone {
    template_uuid = local.tmpl.id

    customize {
      timeout = 20

      dynamic "linux_options" {
        for_each = local.is_windows ? [] : [1]
        content {
          host_name    = var.name
          domain       = var.domain
          hw_clock_utc = true
          time_zone    = var.linux_time_zone
        }
      }

      dynamic "windows_options" {
        for_each = local.is_windows ? [1] : []
        content {
          computer_name         = var.name
          admin_password        = var.admin_password
          time_zone             = var.time_zone
          # Domain join is NOT done here any more (it would store the join
          # credentials in tfstate). The VM boots into a workgroup and the
          # terraform_data.domain_join resource below hands it to Ansible.
          workgroup = var.workgroup
        }
      }

      dynamic "network_interface" {
        for_each = local.nics
        content {
          ipv4_address = network_interface.value.ipv4_address
          ipv4_netmask = network_interface.value.ipv4_address == null ? null : network_interface.value.ipv4_netmask
        }
      }

      ipv4_gateway    = var.ipv4_gateway
      dns_server_list = var.dns_servers
    }
  }

  lifecycle {
    ignore_changes = [clone[0].template_uuid]

    precondition {
      condition     = !local.is_windows || var.admin_password != null
      error_message = "admin_password is required for Windows guests."
    }
    precondition {
      condition     = !var.join_domain || var.ansible != null
      error_message = "join_domain = true needs the ansible server settings (var.ansible)."
    }
    precondition {
      condition     = !var.join_domain || var.wait_for_guest_net_timeout > 0
      error_message = "join_domain = true needs wait_for_guest_net_timeout > 0 so the VM IP is known."
    }
  }
}

# ---------- domain join via Ansible (no credentials in Terraform config or state) ----------
# files/ansible_join.sh pushes files/domain_join.yml + non-secret vars to the Ansible server
# over SSH and runs it. Domain-join secrets are read from the shell environment of the
# Terraform host at run time and exist on the Ansible server only in a temp dir for the run.
locals {
  vm_ip = vsphere_virtual_machine.this.default_ip_address

  join_vars = {
    action     = "join"
    vm_name    = var.name
    guest_type = var.guest_type
    domain     = var.domain
    ou_path    = var.ou_path == null ? "" : var.ou_path
  }
}

resource "terraform_data" "domain_join" {
  count = var.join_domain ? 1 : 0

  # Re-run the join if the VM is ever rebuilt.
  triggers_replace = [vsphere_virtual_machine.this.uuid]

  # Non-secret only (the destroy-time provisioner may only read self).
  input = {
    ssh_target    = var.ansible == null ? "" : "${var.ansible.user}@${var.ansible.host}"
    ssh_key       = var.ansible == null ? "" : (var.ansible.ssh_private_key_file == null ? "" : replace(pathexpand(var.ansible.ssh_private_key_file), "\\", "/"))
    script        = "${replace(abspath(path.module), "\\", "/")}/files/ansible_join.sh"
    playbook_file = "${replace(abspath(path.module), "\\", "/")}/files/domain_join.yml"
    ip            = local.vm_ip
    guest_type    = var.guest_type
    vars_join     = jsonencode(local.join_vars)
    vars_leave    = jsonencode(merge(local.join_vars, { action = "leave" }))
  }

  provisioner "local-exec" {
    interpreter = ["bash", "-c"] # "bash" resolves via PATH (Git for Windows bash on Windows, /bin/bash on Linux)
    command     = "bash \"$SCRIPT\""
    environment = {
      SCRIPT        = self.input.script
      ACTION        = "join"
      SSH_TARGET    = self.input.ssh_target
      SSH_KEY       = self.input.ssh_key
      PLAYBOOK_FILE = self.input.playbook_file
      TARGET_IP     = self.input.ip
      GUEST_TYPE    = self.input.guest_type
      VARS_JSON     = self.input.vars_join
      ADMIN_PW      = var.admin_password == null ? "" : var.admin_password # provisioner env is not stored in state
    }
  }

  # Best effort: leave the domain before the VM is destroyed. Never blocks a destroy.
  provisioner "local-exec" {
    when        = destroy
    on_failure  = continue
    interpreter = ["bash", "-c"] # "bash" resolves via PATH (Git for Windows bash on Windows, /bin/bash on Linux)
    command     = "bash \"$SCRIPT\""
    environment = {
      SCRIPT        = self.input.script
      ACTION        = "leave"
      SSH_TARGET    = self.input.ssh_target
      SSH_KEY       = self.input.ssh_key
      PLAYBOOK_FILE = self.input.playbook_file
      TARGET_IP     = self.input.ip
      GUEST_TYPE    = self.input.guest_type
      VARS_JSON     = self.input.vars_leave
    }
  }
}
