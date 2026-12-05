output "dns_vms" {
  description = "DNS VM identities"
  value = {
    for v in var.dns_vms : v.name => {
      id = v.vm_id
      ip = v.ip
    }
  }
}

output "dns_vip" {
  description = "Virtual IP reserved for the DNS nodes (keepalived)"
  value       = var.dns_vip
}

output "ldap_vms" {
  description = "LDAP VM identities"
  value = {
    for v in var.ldap_vms : v.name => {
      id = v.vm_id
      ip = v.ip
    }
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
