# Creates exactly one Ubuntu or Debian machine that the SSH key can log in to.
#
# Codex Remote gives you these; do not declare them yourself:
#   var.name  var.region  var.size  var.image  var.ssh_public_key  var.user_data  var.tags
#
# Replace "PROVIDER_NAME_..." with the real resource names from the provider's docs:
#   https://search.opentofu.org/provider/PROVIDER_SOURCE

resource "PROVIDER_NAME_ssh_key" "machine" {
  name       = "codex-remote-${var.name}"
  public_key = trimspace(var.ssh_public_key)
}

resource "PROVIDER_NAME_server" "machine" {
  name      = var.name
  region    = var.region
  size      = var.size
  image     = var.image
  ssh_keys  = [PROVIDER_NAME_ssh_key.machine.id]
  user_data = var.user_data

  lifecycle {
    # Setup happens over SSH afterwards. Without this, a newer image would rebuild the machine.
    ignore_changes = [image, user_data]
  }
}

# Every output is required. Use "" for one this cloud does not have.
output "instance_id"   { value = PROVIDER_NAME_server.machine.id }
output "instance_name" { value = PROVIDER_NAME_server.machine.name }
output "public_ipv4"   { value = PROVIDER_NAME_server.machine.ipv4_address }
output "public_ipv6"   { value = "" }
output "private_ipv4"  { value = "" }
output "state"         { value = PROVIDER_NAME_server.machine.status }
