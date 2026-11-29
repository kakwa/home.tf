output "dns_vm" {
  description = "DNS VM identity"
  value = {
    name = var.dns_vm.name
    id   = var.dns_vm.vm_id
    ip   = var.dns_vm.ip
  }
}

output "ldap_vm" {
  description = "LDAP VM identity"
  value = {
    name = var.ldap_vm.name
    id   = var.ldap_vm.vm_id
    ip   = var.ldap_vm.ip
  }
}

output "ansible_master_vm" {
  description = "Ansible master VM identity"
  value = {
    name = var.ansible_master_vm.name
    id   = var.ansible_master_vm.vm_id
    ip   = var.ansible_master_vm.ip
  }
}

output "registry_vm" {
  description = "Registry VM identity"
  value = {
    name = var.registry_vm.name
    id   = var.registry_vm.vm_id
    ip   = var.registry_vm.ip
  }
}

output "devbox_vm" {
  description = "Devbox VM identity"
  value = {
    name = var.devbox_vm.name
    id   = var.devbox_vm.vm_id
    ip   = var.devbox_vm.ip
  }
}

output "inventory_file" {
  description = "Path of the generated Ansible inventory"
  value       = "${path.module}/../../ansible/inventory/infra.yml"
}
