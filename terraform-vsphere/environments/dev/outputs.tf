output "vms" {
  description = "Summary of every VM created in this environment."
  value = {
    for name, m in module.vm : name => {
      ip            = m.ip_address
      all_ips       = m.guest_ip_addresses
      cpu           = m.num_cpus
      memory_mb     = m.memory_mb
      guest_type    = m.guest_type
      domain_joined = m.domain_joined
      uuid          = m.uuid
    }
  }
}
