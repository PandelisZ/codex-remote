# DigitalOcean rejects a second upload of the same public key, so Codex Remote registers its
# key through the API once and passes the id in. That is what `managesSSHKey: false` means.

resource "digitalocean_droplet" "machine" {
  name      = var.name
  region    = var.region
  size      = var.size
  image     = var.image
  ssh_keys  = var.ssh_key_ids
  user_data = var.user_data
  ipv6      = true
  tags      = [for k, v in var.tags : replace("${k}-${v}", ".", "-")]

  lifecycle {
    ignore_changes = [image, user_data]
  }
}

output "instance_id"   { value = digitalocean_droplet.machine.id }
output "instance_name" { value = digitalocean_droplet.machine.name }
output "public_ipv4"   { value = digitalocean_droplet.machine.ipv4_address }
output "public_ipv6"   { value = digitalocean_droplet.machine.ipv6_address }
output "private_ipv4"  { value = digitalocean_droplet.machine.ipv4_address_private }
output "state"         { value = digitalocean_droplet.machine.status }
output "region"        { value = digitalocean_droplet.machine.region }
output "size"          { value = digitalocean_droplet.machine.size }
output "image"         { value = digitalocean_droplet.machine.image }
