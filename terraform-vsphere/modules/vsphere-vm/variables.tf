# ---------- identity ----------
variable "name" {
  description = "VM name. For Windows guests this is also the computer name (max 15 chars)."
  type        = string

  validation {
    condition     = var.guest_type != "windows" || length(var.name) <= 15
    error_message = "Windows computer names must be 15 characters or fewer."
  }
}

variable "guest_type" {
  description = "linux or windows. Decides which guest customization block is used."
  type        = string

  validation {
    condition     = contains(["linux", "windows"], var.guest_type)
    error_message = "guest_type must be \"linux\" or \"windows\"."
  }
}

variable "annotation" {
  description = "Notes shown on the VM in vCenter."
  type        = string
  default     = ""
}

# ---------- placement ----------
variable "datacenter" { type = string }
variable "cluster" { type = string }
variable "datastore" { type = string }
variable "template" {
  description = "Name of the VM template to clone."
  type        = string
}

variable "resource_pool" {
  description = "Optional resource pool name. Defaults to the cluster root pool."
  type        = string
  default     = null
}

variable "folder" {
  description = "Optional vCenter VM folder path (must already exist)."
  type        = string
  default     = null
}

# ---------- sizing ----------
variable "num_cpus" {
  type    = number
  default = 2
}

variable "memory_mb" {
  type    = number
  default = 4096
}

variable "cpu_hot_add" {
  type    = bool
  default = true
}

variable "mem_hot_add" {
  type    = bool
  default = true
}

variable "os_disk_size_gb" {
  description = "OS disk size. null keeps the template size. Never smaller than the template."
  type        = number
  default     = null
}

variable "additional_disks" {
  type = list(object({
    label            = string
    size_gb          = number
    unit_number      = number
    thin_provisioned = optional(bool, true)
    keep_on_remove   = optional(bool, false)
  }))
  default = []

  validation {
    condition     = alltrue([for d in var.additional_disks : d.unit_number >= 1])
    error_message = "additional_disks unit_number must be 1 or higher (0 is the OS disk)."
  }
}

# ---------- network ----------
variable "networks" {
  description = "One entry per NIC. ipv4_address = null means DHCP."
  type = list(object({
    network      = string
    ipv4_address = optional(string)
    ipv4_netmask = optional(number, 24)
  }))

  validation {
    condition     = length(var.networks) >= 1
    error_message = "At least one network is required."
  }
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
  description = "DNS domain (Linux) or AD domain (Windows when join_domain = true)."
  type        = string
  default     = "local"
}

# ---------- guest OS settings ----------
variable "time_zone" {
  description = "Windows time zone index (190 = India Standard Time, 035 = Eastern, 020 = Central, 004 = Pacific)."
  type        = number
  default     = 190
}

variable "linux_time_zone" {
  type    = string
  default = "UTC"
}

variable "admin_password" {
  description = "Local administrator password for Windows guests."
  type        = string
  default     = null
  sensitive   = true
}

variable "join_domain" {
  description = "Join the VM to AD through the Ansible server after it is created."
  type    = bool
  default = false
}

variable "workgroup" {
  type    = string
  default = "WORKGROUP"
}

variable "ou_path" {
  description = "Optional AD OU distinguished name for the computer object, e.g. OU=VDI,DC=corp,DC=example,DC=local."
  type        = string
  default     = null
}

variable "ansible" {
  description = "How to reach the Ansible server that performs the domain join. No secrets here."
  type = object({
    host                 = string
    user                 = string
    ssh_private_key_file = optional(string) # null/omitted = password auth via $SSHPASS
  })
  default = null
}

# ---------- timeouts ----------
variable "wait_for_guest_net_timeout" {
  description = "Minutes to wait for a guest IP. Use 0 to skip waiting."
  type        = number
  default     = 5
}
