# Runs a hello-world Ansible playbook on the Ansible server over SSH.
# Auth: password (default) or private key if ssh_private_key_path is set.
resource "null_resource" "run_ansible_hello" {
  # Force re-run on every apply (this is just a test)
  triggers = {
    always_run = timestamp()
  }

  connection {
    type        = "ssh"
    host        = var.ansible_host
    user        = var.ansible_user
    port        = var.ssh_port
    password    = var.ssh_password != "" ? var.ssh_password : null
    private_key = var.ssh_private_key_path != "" ? file(var.ssh_private_key_path) : null
    timeout     = "2m"
  }

  provisioner "remote-exec" {
    inline = ["mkdir -p ${var.remote_dir}"]
  }

  provisioner "file" {
    source      = "${path.module}/../ansible/hello.yml"
    destination = "${var.remote_dir}/hello.yml"
  }

  provisioner "file" {
    source      = "${path.module}/../ansible/inventory.ini"
    destination = "${var.remote_dir}/inventory.ini"
  }

  provisioner "remote-exec" {
    inline = [
      "cd ${var.remote_dir}",
      "ansible --version | head -1",
      "ansible-playbook -i inventory.ini hello.yml",
    ]
  }
}
