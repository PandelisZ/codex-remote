# Linode insists on a root password when deploying from an image. A random one is made for each
# machine and never kept: the SSH key is what gets you in, and setup turns passwords off.

variable "root_password" {
  type      = string
  sensitive = true
}

resource "linode_instance" "machine" {
  label           = replace(var.name, "/[^A-Za-z0-9-_]/", "-")
  region          = var.region
  type            = var.size
  image           = var.image
  authorized_keys = [trimspace(var.ssh_public_key)]
  root_pass       = var.root_password
  tags            = [for k, v in var.tags : "${k}:${v}"]

  metadata {
    user_data = base64encode(var.user_data)
  }

  lifecycle {
    ignore_changes = [image, metadata, root_pass]
  }
}

output "instance_id"   { value = linode_instance.machine.id }
output "instance_name" { value = linode_instance.machine.label }
output "public_ipv4"   { value = linode_instance.machine.ip_address }
output "public_ipv6"   { value = split("/", linode_instance.machine.ipv6)[0] }
output "private_ipv4"  { value = "" }
output "state"         { value = linode_instance.machine.status }
output "region"        { value = linode_instance.machine.region }
output "size"          { value = linode_instance.machine.type }
output "image"         { value = linode_instance.machine.image }
