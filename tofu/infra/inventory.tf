# Generate an Ansible inventory for the infra VMs (same convention as
# terraform/inventory.tf). The file is written into the ansible inventory
# directory so the VMs are part of the default inventory; it is overwritten
# on every apply and not tracked in git.
#
# The template language cannot reference for-loop variables, so the per-group
# host blocks are rendered here and passed to the template as plain strings.
locals {
  dns_hosts = trimsuffix(join("", [
    for v in var.dns_vms : format("        %s:\n          ansible_host: %s\n", v.name, v.ip)
  ]), "\n")

  ldap_hosts = trimsuffix(join("", [
    for v in var.ldap_vms : format("        %s:\n          ansible_host: %s\n", v.name, v.ip)
  ]), "\n")
}

resource "local_file" "inventory" {
  content = templatefile("${path.module}/inventory.yml.tpl", {
    dns_hosts         = local.dns_hosts
    ldap_hosts        = local.ldap_hosts
    ansible_master_vm = var.ansible_master_vm
    registry_vm       = var.registry_vm
    devbox_vm         = var.devbox_vm
    vm_admin_user     = var.vm_admin_user
  })
  filename        = "${path.module}/../../ansible/inventory/infra.yml"
  file_permission = "0644"
}
