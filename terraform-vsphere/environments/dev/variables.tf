# ---------- connection ----------
variable "vsphere_server" {
  type = string
}

variable "vsphere_user" {
  type = string
}

variable "vsphere_password" {
  type      = string
  sensitive = true
}

variable "allow_unverified_ssl" {
  type    = bool
  default = false
}

# ---------- environment defaults (any VM can override these) ----------
variable "environment" {
  type = string

  validation {
    condition     = contains(["dev", "test", "prod"], var.environment)
    error_message = "environment must be dev, test or prod."
  }
}

variable "datacenter" { type = string }
variable "cluster" { type = string }
variable "datastore" { type = string }
variable "network" { type = string }

variable "linux_template" {
  type    = string
  default = null
}

variable "windows_template" {
  type    = string
  default = null
}

variable "folder" {
  type    = string
  default = null
}

variable "resource_pool" {
  type    = string
  default = null
}

variable "ipv4_gateway" {
  type    = string
  default = null
}

variable "dns_servers" {
  type    = list(string)
  default = []
}

variable "domain" {
  type    = string
  default = "local"
}

# ---------- secrets: pass via TF_VAR_* or a CI secret store, never commit ----------
variable "windows_admin_password" {
  type      = string
  default   = null
  sensitive = true
}

# ---------- Ansible server that performs the AD join (no secrets) ----------
variable "ansible_server" {
  description = "SSH access to the Ansible server. Domain-join credentials live THERE, not in Terraform."
  type = object({
    host                 = string
    user                 = string
    ssh_private_key_file = optional(string) # null/omitted = password auth via $SSHPASS
  })
  default = null
}

# ---------- the VM fleet: one map entry = one VM ----------
variable "vms" {
  description = "Map of VMs to create. The key is the VM name."
  type = map(object({
    guest_type    = string # linux | windows
    template      = optional(string)
    cluster       = optional(string)
    datastore     = optional(string)
    resource_pool = optional(string)
    folder        = optional(string)
    annotation    = optional(string)

    num_cpus        = optional(number, 2)
    memory_mb       = optional(number, 4096)
    os_disk_size_gb = optional(number)
    cpu_hot_add     = optional(bool, true)
    mem_hot_add     = optional(bool, true)

    additional_disks = optional(list(object({
      label            = string
      size_gb          = number
      unit_number      = number
      thin_provisioned = optional(bool, true)
      keep_on_remove   = optional(bool, false)
    })), [])

    networks = optional(list(object({
      network      = optional(string)
      ipv4_address = optional(string)
      ipv4_netmask = optional(number, 24)
    })), [])

    ipv4_gateway = optional(string)
    dns_servers  = optional(list(string))
    domain       = optional(string)
    time_zone    = optional(number, 190)
    join_domain  = optional(bool, false)
    workgroup    = optional(string, "WORKGROUP")
    ou_path      = optional(string)
  }))
  default = {}
}

# ---------- VMs requested through the portal (portal.auto.tfvars.json, written by portal/server.ps1) ----------
variable "portal_vms" {
  description = "VMs added by the request portal. Merged with var.vms. Do not edit by hand unless you know why."
  type = map(object({
    guest_type    = string # linux | windows
    template      = optional(string)
    cluster       = optional(string)
    datastore     = optional(string)
    resource_pool = optional(string)
    folder        = optional(string)
    annotation    = optional(string)

    num_cpus        = optional(number, 2)
    memory_mb       = optional(number, 4096)
    os_disk_size_gb = optional(number)
    cpu_hot_add     = optional(bool, true)
    mem_hot_add     = optional(bool, true)

    additional_disks = optional(list(object({
      label            = string
      size_gb          = number
      unit_number      = number
      thin_provisioned = optional(bool, true)
      keep_on_remove   = optional(bool, false)
    })), [])

    networks = optional(list(object({
      network      = optional(string)
      ipv4_address = optional(string)
      ipv4_netmask = optional(number, 24)
    })), [])

    ipv4_gateway = optional(string)
    dns_servers  = optional(list(string))
    domain       = optional(string)
    time_zone    = optional(number, 190)
    join_domain  = optional(bool, false)
    workgroup    = optional(string, "WORKGROUP")
    ou_path      = optional(string)
  }))
  default = {}
}
