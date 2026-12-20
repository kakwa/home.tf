# Debian cloud image, downloaded on the PVE node to `local` (dir storage).
# All VMs import their boot disk from this file into `local-lvm`.
resource "proxmox_download_file" "debian" {
  node_name    = var.pve_node
  datastore_id = var.image_datastore
  content_type = "import"
  file_name    = var.debian_image_filename
  url          = var.debian_image_url
}

# DNS VMs (dns1, dns2). var.dns_vip is reserved for a keepalived VIP
# floating between them; the VMs themselves use their own static IPs.
#
# Cloud-init is applied through proxmox_cloudinit_bootstrap (ssh_cert.tf) with
# a temporary NoCloud seed ISO, so these VMs carry no `initialization` block;
# hostname, user, network and DNS settings all live in the rendered user-data.
resource "proxmox_virtual_environment_vm" "dns" {
  for_each  = { for v in var.dns_vms : v.name => v }
  name      = each.value.name
  node_name = var.pve_node
  vm_id     = each.value.vm_id
  pool_id   = var.pve_pool
  machine   = "q35"
  tags      = var.vm_tags

  # Created stopped; proxmox_cloudinit_bootstrap attaches the seed ISO and
  # starts the VM. Ignore later drift so it is not stopped again on re-apply.
  started = false

  # The bootstrap leaves the VM running; force-stop it on destroy.
  stop_on_destroy = true
  on_boot         = true

  cpu {
    type  = "host"
    cores = var.vm_cores
  }

  memory {
    dedicated = var.vm_ram_mb
  }

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = var.vm_disk_size_gb
    import_from  = proxmox_download_file.debian.id
  }

  network_device {
    bridge = var.vm_bridge
  }

  # Workaround: Debian 12+ cloud images kernel-panic on boot-disk resize
  # unless a serial device is present (bpg/proxmox issue).
  serial_device {
    device = "socket"
  }

  # Empty CD-ROM the bootstrap attaches its temporary NoCloud seed ISO to.
  cdrom {
    interface = "ide0"
    file_id   = "none"
  }

  # qemu-guest-agent: installed by the user-data; required for the bootstrap
  # and for the certificate provisioning (file-read/file-write) below.
  agent {
    enabled = true

    # Do not block on agent networking; cloud-init is still configuring the guest.
    wait_for_ip {
      disabled = true
    }
  }

  lifecycle {
    ignore_changes = [started]
  }
}

# LDAP VMs (ldap1, ldap2)
resource "proxmox_virtual_environment_vm" "ldap" {
  for_each  = { for v in var.ldap_vms : v.name => v }
  name      = each.value.name
  node_name = var.pve_node
  vm_id     = each.value.vm_id
  pool_id   = var.pve_pool
  machine   = "q35"
  tags      = var.vm_tags

  # Created stopped; proxmox_cloudinit_bootstrap (ssh_cert.tf) starts it.
  started = false

  stop_on_destroy = true
  on_boot         = true

  cpu {
    type  = "host"
    cores = var.vm_cores
  }

  memory {
    dedicated = var.vm_ram_mb
  }

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = var.vm_disk_size_gb
    import_from  = proxmox_download_file.debian.id
  }

  network_device {
    bridge = var.vm_bridge
  }

  serial_device {
    device = "socket"
  }

  cdrom {
    interface = "ide0"
    file_id   = "none"
  }

  agent {
    enabled = true

    wait_for_ip {
      disabled = true
    }
  }

  lifecycle {
    ignore_changes = [started]
  }
}

# Ansible master VM
resource "proxmox_virtual_environment_vm" "ansible_master" {
  name      = var.ansible_master_vm.name
  node_name = var.pve_node
  vm_id     = var.ansible_master_vm.vm_id
  pool_id   = var.pve_pool
  machine   = "q35"
  tags      = var.vm_tags

  # Created stopped; proxmox_cloudinit_bootstrap (ssh_cert.tf) starts it.
  started = false

  stop_on_destroy = true
  on_boot         = true

  cpu {
    type  = "host"
    cores = var.vm_cores
  }

  memory {
    dedicated = var.vm_ram_mb
  }

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = var.vm_disk_size_gb
    import_from  = proxmox_download_file.debian.id
  }

  network_device {
    bridge = var.vm_bridge
  }

  serial_device {
    device = "socket"
  }

  cdrom {
    interface = "ide0"
    file_id   = "none"
  }

  agent {
    enabled = true

    wait_for_ip {
      disabled = true
    }
  }

  lifecycle {
    ignore_changes = [started]
  }
}

# Registry VM (Docker registry data lives on its boot disk)
resource "proxmox_virtual_environment_vm" "registry" {
  name      = var.registry_vm.name
  node_name = var.pve_node
  vm_id     = var.registry_vm.vm_id
  pool_id   = var.pve_pool
  machine   = "q35"
  tags      = var.vm_tags

  # Created stopped; proxmox_cloudinit_bootstrap (ssh_cert.tf) starts it.
  started = false

  stop_on_destroy = true
  on_boot         = true

  cpu {
    type  = "host"
    cores = var.vm_cores
  }

  memory {
    dedicated = var.vm_ram_mb
  }

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = var.registry_disk_size_gb
    import_from  = proxmox_download_file.debian.id
  }

  network_device {
    bridge = var.vm_bridge
  }

  serial_device {
    device = "socket"
  }

  cdrom {
    interface = "ide0"
    file_id   = "none"
  }

  agent {
    enabled = true

    wait_for_ip {
      disabled = true
    }
  }

  lifecycle {
    ignore_changes = [started]
  }
}

# Dev box VM
resource "proxmox_virtual_environment_vm" "devbox" {
  name      = var.devbox_vm.name
  node_name = var.pve_node
  vm_id     = var.devbox_vm.vm_id
  pool_id   = var.pve_pool
  machine   = "q35"
  tags      = var.vm_tags

  # Created stopped; proxmox_cloudinit_bootstrap (ssh_cert.tf) starts it.
  started = false

  stop_on_destroy = true
  on_boot         = true

  cpu {
    type  = "host"
    cores = var.devbox_cores
  }

  memory {
    dedicated = var.devbox_ram_mb
  }

  disk {
    datastore_id = var.vm_datastore
    interface    = "scsi0"
    size         = var.devbox_disk_size_gb
    import_from  = proxmox_download_file.debian.id
  }

  network_device {
    bridge = var.vm_bridge
  }

  serial_device {
    device = "socket"
  }

  cdrom {
    interface = "ide0"
    file_id   = "none"
  }

  agent {
    enabled = true

    wait_for_ip {
      disabled = true
    }
  }

  lifecycle {
    ignore_changes = [started]
  }
}
