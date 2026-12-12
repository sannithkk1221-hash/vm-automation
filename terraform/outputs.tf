output "ansible_server" {
  value = "${var.ansible_user}@${var.ansible_host}"
}

output "playbook_location" {
  value = "${var.remote_dir}/hello.yml"
}
