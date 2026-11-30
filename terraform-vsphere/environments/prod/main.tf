module "vm" {
  source   = "../../modules/vsphere-vm"
  for_each = merge(var.vms, var.portal_vms)

  name       = each.key
  guest_type = each.value.guest_type
  annotation = coalesce(each.value.annotation, "${each.key} (${var.environment}) managed by Terraform")

  # placement: per-VM value wins, otherwise the environment default
  datacenter    = var.datacenter
  cluster       = coalesce(each.value.cluster, var.cluster)
  datastore     = coalesce(each.value.datastore, var.datastore)
  resource_pool = each.value.resource_pool != null ? each.value.resource_pool : var.resource_pool
  folder        = each.value.folder != null ? each.value.folder : var.folder
  template = coalesce(
    each.value.template,
    each.value.guest_type == "windows" ? var.windows_template : var.linux_template
  )

  # sizing
  num_cpus         = each.value.num_cpus
  memory_mb        = each.value.memory_mb
  os_disk_size_gb  = each.value.os_disk_size_gb
  cpu_hot_add      = each.value.cpu_hot_add
  mem_hot_add      = each.value.mem_hot_add
  additional_disks = each.value.additional_disks

  # network: no networks listed = one DHCP NIC on the environment network
  networks = (
    length(each.value.networks) > 0
    ? [for n in each.value.networks : {
      network      = coalesce(n.network, var.network)
      ipv4_address = n.ipv4_address
      ipv4_netmask = n.ipv4_netmask
    }]
    : [{ network = var.network, ipv4_address = null, ipv4_netmask = 24 }]
  )
  ipv4_gateway = each.value.ipv4_gateway != null ? each.value.ipv4_gateway : var.ipv4_gateway
  dns_servers  = each.value.dns_servers != null ? each.value.dns_servers : var.dns_servers
  domain       = each.value.domain != null ? each.value.domain : var.domain

  # guest OS
  time_zone             = each.value.time_zone
  join_domain           = each.value.join_domain
  workgroup             = each.value.workgroup
  admin_password        = var.windows_admin_password
  ou_path               = each.value.ou_path
  ansible               = var.ansible_server
}
