# Hetzner rejects a second upload of the same public key, so Codex Remote registers its key
# through the API once and passes the id in. That is what `managesSSHKey: false` means.

resource "hcloud_server" "machine" {
  name        = var.name
  server_type = var.size
  image       = var.image
  location    = var.region
  ssh_keys    = var.ssh_key_ids
  user_data   = var.user_data
  labels      = var.tags

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  lifecycle {
    # The image is only the starting point; Codex Remote configures the machine over SSH
    # afterwards. Reacting to an image change would destroy and rebuild it.
    ignore_changes = [image, user_data]
  }
}

output "instance_id"   { value = hcloud_server.machine.id }
output "instance_name" { value = hcloud_server.machine.name }
output "public_ipv4"   { value = hcloud_server.machine.ipv4_address }
output "public_ipv6"   { value = hcloud_server.machine.ipv6_address }
output "private_ipv4"  { value = "" }
output "state"         { value = hcloud_server.machine.status }
output "region"        { value = hcloud_server.machine.location }
output "size"          { value = hcloud_server.machine.server_type }
output "image"         { value = hcloud_server.machine.image }
