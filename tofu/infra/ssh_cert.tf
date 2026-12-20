# SSH host/user certificate workflow for the infra VMs.
#
# Adapted from ssh_host_keys/proxmox/ (single-VM example) to the whole infra
# pool, using bpg/proxmox >= 0.126 primitives only:
#
#   1. The VMs are created stopped (main.tf) with an empty CD-ROM slot.
#   2. proxmox_cloudinit_bootstrap attaches a temporary NoCloud seed ISO
#      (rendered user-data + netplan network-config), starts the VM, waits for
#      cloud-init to finish through the qemu guest agent, then ejects the ISO.
#   3. null_resource + curl (scripts/) poll the guest-agent info endpoint as a
#      readiness safety net.
#   4. The guest's SSH host public key is fetched through the guest-agent
#      file-read API (scripts/fetch_host_public_key.sh).
#   5. The key is signed locally with the host CA (scripts/sign_host_key.sh);
#      the CA private key never leaves this workstation.
#   6. The signed certificate is published into the guest through the
#      guest-agent file-write API and verified by read-back
#      (scripts/publish_host_certificate.sh). The guest-side waiter
#      (cloud-init/user-data.tftpl + scripts/wait_for_ssh_host_cert.sh) then
#      validates it and enables sshd.
#
# Artifacts (fetched public keys, signed certificates) are stored under
# .generated/<vm_name>/ (gitignored).
#
# Note: cloud-init seeds apply on the VM's first boot only. Changing the
# user-data later requires replacing the VM (-replace=...) to take effect;
# the bootstrap resources are wired with replace_triggered_by for that case.

locals {
  ssh_zone = trimsuffix(var.dns_zone, ".")

  # All infra VMs keyed by name, with everything the certificate flow needs.
  # instance_id changes when a VM is recreated and re-triggers the chain.
  ssh_cert_vms = merge(
    { for v in var.dns_vms : v.name => {
      name        = v.name
      vm_id       = v.vm_id
      ip          = v.ip
      dns         = var.dns_upstream_servers
      instance_id = proxmox_virtual_environment_vm.dns[v.name].id
    } },
    { for v in var.ldap_vms : v.name => {
      name        = v.name
      vm_id       = v.vm_id
      ip          = v.ip
      dns         = v.dns
      instance_id = proxmox_virtual_environment_vm.ldap[v.name].id
    } },
    {
      (var.ansible_master_vm.name) = {
        name        = var.ansible_master_vm.name
        vm_id       = var.ansible_master_vm.vm_id
        ip          = var.ansible_master_vm.ip
        dns         = var.ansible_master_vm.dns
        instance_id = proxmox_virtual_environment_vm.ansible_master.id
      }
      (var.registry_vm.name) = {
        name        = var.registry_vm.name
        vm_id       = var.registry_vm.vm_id
        ip          = var.registry_vm.ip
        dns         = var.registry_vm.dns
        instance_id = proxmox_virtual_environment_vm.registry.id
      }
      (var.devbox_vm.name) = {
        name        = var.devbox_vm.name
        vm_id       = var.devbox_vm.vm_id
        ip          = var.devbox_vm.ip
        dns         = var.devbox_vm.dns
        instance_id = proxmox_virtual_environment_vm.devbox.id
      }
    }
  )

  # NIC MACs assigned by PVE, used to match the NIC in the netplan config
  # (guest interface names are unpredictable).
  ssh_vm_macs = merge(
    { for k, v in proxmox_virtual_environment_vm.dns : k => lower(v.network_device[0].mac_address) },
    { for k, v in proxmox_virtual_environment_vm.ldap : k => lower(v.network_device[0].mac_address) },
    {
      (var.ansible_master_vm.name) = lower(proxmox_virtual_environment_vm.ansible_master.network_device[0].mac_address)
      (var.registry_vm.name)       = lower(proxmox_virtual_environment_vm.registry.network_device[0].mac_address)
      (var.devbox_vm.name)         = lower(proxmox_virtual_environment_vm.devbox.network_device[0].mac_address)
    }
  )

  # Host certificate principals: VM name, FQDN under var.dns_zone, and the
  # static IPv4 address, so clients can verify by name or by IP.
  ssh_host_principals = {
    for name, vm in local.ssh_cert_vms : name => [
      vm.name,
      "${vm.name}.${local.ssh_zone}",
      vm.ip,
    ]
  }

  ssh_host_principals_csv = {
    for name, principals in local.ssh_host_principals : name => join(",", principals)
  }

  # Principals allowed for user-certificate authentication.
  ssh_user_principals = length(var.ssh_user_certificate_principals) > 0 ? var.ssh_user_certificate_principals : [var.vm_admin_user]

  ssh_host_ca_public_key = trimspace(file(var.ssh_host_ca_public_key_file))
  ssh_user_ca_public_key = trimspace(file(var.ssh_user_ca_public_key_file))

  # Rendered cloud-init user-data per VM (hostname, admin user, CA keys,
  # sshd drop-in, host-key waiter script).
  ssh_user_data = {
    for name, vm in local.ssh_cert_vms : name => templatefile("${path.module}/cloud-init/user-data.tftpl", {
      hostname                    = vm.name
      fqdn                        = "${vm.name}.${local.ssh_zone}"
      admin_user                  = var.vm_admin_user
      ssh_authorized_keys         = var.vm_authorized_keys
      host_ca_public_key          = local.ssh_host_ca_public_key
      user_ca_public_key          = local.ssh_user_ca_public_key
      guest_host_key_path         = var.guest_host_key_path
      guest_host_key_path_no_pub  = trimsuffix(var.guest_host_key_path, ".pub")
      guest_host_cert_path        = var.guest_host_cert_path
      guest_user_ca_path          = var.guest_user_ca_path
      user_certificate_principals = local.ssh_user_principals
      wait_script_content         = file("${path.module}/scripts/wait_for_ssh_host_cert.sh")
    })
  }

  # NoCloud network-config (netplan v2) per VM: static IPv4 matched by MAC.
  ssh_network_config = {
    for name, vm in local.ssh_cert_vms : name => yamlencode({
      network = {
        version = 2
        ethernets = {
          nic0 = {
            match = {
              macaddress = local.ssh_vm_macs[name]
            }
            addresses = ["${vm.ip}/${var.vm_subnet_mask}"]
            routes = [
              { to = "default", via = var.vm_gateway },
            ]
            nameservers = {
              addresses = vm.dns
            }
          }
        }
      }
    })
  }

  # Guest-agent API base per VM.
  ssh_guest_agent_base = {
    for name, vm in local.ssh_cert_vms : name => "${var.pve_endpoint}/api2/json/nodes/${var.pve_node}/qemu/${vm.vm_id}/agent"
  }

  # Local artifact paths per VM.
  ssh_local_paths = {
    for name in keys(local.ssh_cert_vms) : name => {
      pub_key = "${path.module}/.generated/${name}/ssh_host_ed25519_key.pub"
      cert    = "${path.module}/.generated/${name}/ssh_host_ed25519_key-cert.pub"
      meta    = "${path.module}/.generated/${name}/ssh_host_ed25519_host_key.txt"
    }
  }
}

# 2) Bootstrap each VM with cloud-init via a temporary NoCloud seed ISO.
# One resource per VM resource so replace_triggered_by can reference the
# matching VM instance; the seed applies on the VM's first boot only.
resource "proxmox_cloudinit_bootstrap" "dns" {
  for_each = { for v in var.dns_vms : v.name => v }

  vm_id        = each.value.vm_id
  datastore_id = var.image_datastore

  user_data      = local.ssh_user_data[each.key]
  network_config = local.ssh_network_config[each.key]

  lifecycle {
    # Re-bootstrap a replaced VM (cloud-init applies the seed on first boot only).
    replace_triggered_by = [proxmox_virtual_environment_vm.dns[each.key].id]
  }
}

resource "proxmox_cloudinit_bootstrap" "ldap" {
  for_each = { for v in var.ldap_vms : v.name => v }

  vm_id        = each.value.vm_id
  datastore_id = var.image_datastore

  user_data      = local.ssh_user_data[each.key]
  network_config = local.ssh_network_config[each.key]

  lifecycle {
    replace_triggered_by = [proxmox_virtual_environment_vm.ldap[each.key].id]
  }
}

resource "proxmox_cloudinit_bootstrap" "ansible_master" {
  vm_id        = var.ansible_master_vm.vm_id
  datastore_id = var.image_datastore

  user_data      = local.ssh_user_data[var.ansible_master_vm.name]
  network_config = local.ssh_network_config[var.ansible_master_vm.name]

  lifecycle {
    replace_triggered_by = [proxmox_virtual_environment_vm.ansible_master.id]
  }
}

resource "proxmox_cloudinit_bootstrap" "registry" {
  vm_id        = var.registry_vm.vm_id
  datastore_id = var.image_datastore

  user_data      = local.ssh_user_data[var.registry_vm.name]
  network_config = local.ssh_network_config[var.registry_vm.name]

  lifecycle {
    replace_triggered_by = [proxmox_virtual_environment_vm.registry.id]
  }
}

resource "proxmox_cloudinit_bootstrap" "devbox" {
  vm_id        = var.devbox_vm.vm_id
  datastore_id = var.image_datastore

  user_data      = local.ssh_user_data[var.devbox_vm.name]
  network_config = local.ssh_network_config[var.devbox_vm.name]

  lifecycle {
    replace_triggered_by = [proxmox_virtual_environment_vm.devbox.id]
  }
}

# 3) Safety net: wait for the qemu guest agent to answer before touching
# guest files. The bootstrap already waited for cloud-init through the agent.
resource "null_resource" "wait_for_guest_agent" {
  for_each = local.ssh_cert_vms

  triggers = {
    vm_instance_id = each.value.instance_id
  }

  provisioner "local-exec" {
    command = <<-EOT
      "${path.module}/scripts/wait_for_guest_agent.sh" \
        "${local.ssh_guest_agent_base[each.key]}" \
        "${var.pve_infra_token_file}" \
        "${var.guest_agent_ready_max_retries}" \
        "${var.guest_agent_ready_retry_interval_seconds}"
    EOT
  }

  depends_on = [
    proxmox_cloudinit_bootstrap.dns,
    proxmox_cloudinit_bootstrap.ldap,
    proxmox_cloudinit_bootstrap.ansible_master,
    proxmox_cloudinit_bootstrap.registry,
    proxmox_cloudinit_bootstrap.devbox,
  ]
}

# 4) Fetch the guest's SSH host public key through the guest-agent file-read
# API and store it under .generated/<vm_name>/.
resource "null_resource" "fetch_host_public_key" {
  for_each = local.ssh_cert_vms

  triggers = {
    vm_instance_id = each.value.instance_id
  }

  provisioner "local-exec" {
    command = <<-EOT
      "${path.module}/scripts/fetch_host_public_key.sh" \
        "${local.ssh_guest_agent_base[each.key]}" \
        "${var.pve_infra_token_file}" \
        "${local.ssh_local_paths[each.key].pub_key}" \
        "${var.guest_host_key_path}" \
        "${var.guest_agent_file_read_max_retries}" \
        "${var.guest_agent_file_read_retry_interval_seconds}"
    EOT
  }

  depends_on = [null_resource.wait_for_guest_agent]
}

# 5) Sign the fetched host public key with the host CA (local ssh-keygen).
# The CA private key stays on this workstation and is never uploaded.
resource "null_resource" "sign_host_key" {
  for_each = local.ssh_cert_vms

  triggers = {
    vm_instance_id = each.value.instance_id
    principals     = local.ssh_host_principals_csv[each.key]
    validity       = var.host_certificate_validity
    ca_pub         = sha256(local.ssh_host_ca_public_key)
  }

  provisioner "local-exec" {
    command = <<-EOT
      "${path.module}/scripts/sign_host_key.sh" \
        "${var.ssh_host_ca_private_key_path}" \
        "${each.key}" \
        "${local.ssh_host_principals_csv[each.key]}" \
        "${var.host_certificate_validity}" \
        "${local.ssh_local_paths[each.key].pub_key}" \
        "${local.ssh_local_paths[each.key].cert}" \
        "${local.ssh_local_paths[each.key].meta}"
    EOT
  }

  depends_on = [null_resource.fetch_host_public_key]
}

# 6) Publish the signed certificate into the guest through the guest-agent
# file-write API and verify it by read-back. The guest-side waiter then
# enables sshd once the certificate is in place.
resource "null_resource" "publish_host_certificate" {
  for_each = local.ssh_cert_vms

  triggers = {
    vm_instance_id = each.value.instance_id
    principals     = local.ssh_host_principals_csv[each.key]
    validity       = var.host_certificate_validity
    ca_pub         = sha256(local.ssh_host_ca_public_key)
  }

  provisioner "local-exec" {
    command = <<-EOT
      "${path.module}/scripts/publish_host_certificate.sh" \
        "${var.guest_host_cert_path}" \
        "${local.ssh_local_paths[each.key].cert}" \
        "${local.ssh_guest_agent_base[each.key]}" \
        "${var.pve_infra_token_file}" \
        "${var.guest_agent_file_write_max_retries}" \
        "${var.guest_agent_file_write_retry_interval_seconds}"
    EOT
  }

  depends_on = [null_resource.sign_host_key]
}

output "ssh_host_certificate_principals" {
  description = "Principals embedded in each VM's signed SSH host certificate"
  value       = local.ssh_host_principals
}

output "ssh_host_certificates" {
  description = "Signed SSH host certificates: local artifact path and guest install path per VM"
  value = {
    for name in keys(local.ssh_cert_vms) : name => {
      local_path = local.ssh_local_paths[name].cert
      guest_path = var.guest_host_cert_path
    }
  }
}

output "ssh_user_certificate_principals" {
  description = "Principals accepted for user-certificate authentication (admin user)"
  value       = local.ssh_user_principals
}

output "vm_ipv4_addresses" {
  description = "IPv4 addresses reported by the guest agent after bootstrap, keyed by guest interface name"
  value = merge(
    { for k, v in proxmox_cloudinit_bootstrap.dns : k => v.ipv4_addresses },
    { for k, v in proxmox_cloudinit_bootstrap.ldap : k => v.ipv4_addresses },
    {
      (var.ansible_master_vm.name) = proxmox_cloudinit_bootstrap.ansible_master.ipv4_addresses
      (var.registry_vm.name)       = proxmox_cloudinit_bootstrap.registry.ipv4_addresses
      (var.devbox_vm.name)         = proxmox_cloudinit_bootstrap.devbox.ipv4_addresses
    }
  )
}