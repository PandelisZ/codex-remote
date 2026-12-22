# The Vultr provider marks api_key required, so it is a variable. It arrives from the
# environment as TF_VAR_vultr_api_key, which keeps it out of these files and out of the state.
#
# Vultr identifies images by number, so the name is looked up here.

variable "vultr_api_key" {
  type      = string
  sensitive = true
  default   = ""
}

data "vultr_os" "image" {
  filter {
    name   = "name"
    values = [var.image]
  }
}

resource "vultr_ssh_key" "machine" {
  name    = "codex-remote-${var.name}"
  ssh_key = trimspace(var.ssh_public_key)
}

resource "vultr_instance" "machine" {
  label       = var.name
  hostname    = replace(var.name, "/[^A-Za-z0-9-]/", "-")
  region      = var.region
  plan        = var.size
  os_id       = data.vultr_os.image.id
  ssh_key_ids = [vultr_ssh_key.machine.id]
  user_data   = var.user_data
  enable_ipv6 = true
  tags        = [for k, v in var.tags : "${k}-${v}"]

  lifecycle {
    ignore_changes = [os_id, user_data]
  }
}

output "instance_id"   { value = vultr_instance.machine.id }
output "instance_name" { value = vultr_instance.machine.label }
output "public_ipv4"   { value = vultr_instance.machine.main_ip }
output "public_ipv6"   { value = vultr_instance.machine.v6_main_ip }
output "private_ipv4"  { value = vultr_instance.machine.internal_ip }
output "state"         { value = vultr_instance.machine.status }
output "region"        { value = vultr_instance.machine.region }
output "size"          { value = vultr_instance.machine.plan }
output "image"         { value = data.vultr_os.image.name }
