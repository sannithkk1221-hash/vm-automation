variable "ansible_host" {
  description = "IP or hostname of the Ansible server"
  type        = string
}

variable "ansible_user" {
  description = "SSH user on the Ansible server"
  type        = string
}

variable "ssh_private_key_path" {
  description = "Path (on the Jenkins agent) to the SSH private key for the Ansible server"
  type        = string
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
