output "id" {
  value = vsphere_virtual_machine.this.id
}

output "name" {
  value = vsphere_virtual_machine.this.name
}

output "uuid" {
  value = vsphere_virtual_machine.this.uuid
}

output "ip_address" {
  description = "Primary guest IP (needs VMware Tools running)."
  value       = vsphere_virtual_machine.this.default_ip_address
}

output "guest_ip_addresses" {
  value = vsphere_virtual_machine.this.guest_ip_addresses
}

output "num_cpus" {
  value = vsphere_virtual_machine.this.num_cpus
}

output "memory_mb" {
  value = vsphere_virtual_machine.this.memory
}

output "guest_type" {
  value = var.guest_type
}

output "domain_joined" {
  value = var.join_domain
}
