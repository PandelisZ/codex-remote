# Fills the New Machine form from the live account. Reads only; creates nothing.

data "linode_regions" "all" {}
data "linode_instance_types" "all" {}

output "regions" {
  value = [for r in data.linode_regions.all.regions : {
    id      = r.id
    label   = r.id
    country = r.country
  }]
}

# Linode reports memory and disk in megabytes.
output "sizes" {
  value = [for t in data.linode_instance_types.all.types : {
    id            = t.id
    label         = t.label
    vcpus         = t.vcpus
    memory_gb     = t.memory / 1024
    disk_gb       = floor(t.disk / 1024)
    monthly_price = try(tolist(t.price)[0].monthly, null)
  }]
}
