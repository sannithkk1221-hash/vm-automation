variable "ansible_host" {
  description = "IP or hostname of the Ansible server"
  type        = string
}

variable "ansible_user" {
  description = "SSH user on the Ansible server"
  type        = string
}

variable "ssh_password" {
  description = "SSH password (used when no private key is given)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "ssh_private_key_path" {
  description = "Optional: path to SSH private key. Leave empty to use password auth."
  type        = string
  default     = ""
}

variable "ssh_port" {
  type    = number
  default = 22
}

variable "remote_dir" {
  description = "Directory on the Ansible server where playbook files are copied"
  type        = string
  default     = "/tmp/tf-ansible-hello"
}
