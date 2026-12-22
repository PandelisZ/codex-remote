# Scaleway keys are account-wide and picked up at boot, so nothing refers to this one by name.

resource "scaleway_iam_ssh_key" "machine" {
  name       = "codex-remote-${var.name}"
  public_key = trimspace(var.ssh_public_key)
}

# A Scaleway instance has no public address unless one is attached, so reserve it
# explicitly rather than relying on a dynamic one that can change on reboot.
resource "scaleway_instance_ip" "machine" {
  zone = var.region
}

resource "scaleway_instance_server" "machine" {
  name  = var.name
  type  = var.size
  image = var.image
  zone  = var.region
  ip_id = scaleway_instance_ip.machine.id
  tags  = [for k, v in var.tags : "${k}-${v}"]

  user_data = {
    cloud-init = var.user_data
  }

  # The key has to exist before the server boots, or cloud-init installs nothing.
  depends_on = [scaleway_iam_ssh_key.machine]

  lifecycle {
    ignore_changes = [image, user_data]
  }
}

output "instance_id"   { value = scaleway_instance_server.machine.id }
output "instance_name" { value = scaleway_instance_server.machine.name }
output "public_ipv4"   { value = scaleway_instance_ip.machine.address }
output "public_ipv6" {
  value = try([for ip in scaleway_instance_server.machine.public_ips :
               ip.address if ip.family == "inet6"][0], "")
}
output "private_ipv4" {
  value = try(scaleway_instance_server.machine.private_ips[0].address, "")
}
output "state"  { value = scaleway_instance_server.machine.state }
output "region" { value = scaleway_instance_server.machine.zone }
output "size"   { value = scaleway_instance_server.machine.type }
output "image"  { value = scaleway_instance_server.machine.image }
