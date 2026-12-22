# PVE endpoint and credentials
variable "pve_endpoint" {
  description = "Proxmox VE API endpoint"
  type        = string
  default     = "https://192.168.1.30:8006"
}

variable "pve_infra_token_file" {
  description = "Path to the infra pool API token secret (file contains only the secret UUID)"
  type        = string
  default     = "../../ansible/pve_pools/infra.token"
}

variable "pve_node" {
  description = "PVE node to place the VMs on"
  type        = string
  default     = "pve"
}

variable "pve_pool" {
  description = "PVE pool the VMs are added to"
  type        = string
  default     = "infra"
}

# Cloud image
variable "debian_image_url" {
  description = "Debian cloud image URL"
  type        = string
  default     = "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.qcow2"
}

variable "debian_image_filename" {
  description = "Debian cloud image filename as stored on the PVE node"
  type        = string
  default     = "infra_debian-13-generic-amd64.qcow2"
}

variable "image_datastore" {
  description = "PVE storage the cloud image is downloaded to (dir storage with import content)"
  type        = string
  default     = "local"
}

# VM sizing (infra pool quotas: 7 VMs, 40 GB RAM, 640 GB disk)
variable "vm_datastore" {
  description = "PVE storage for VM disks (LVM thin)"
  type        = string
  default     = "local-lvm"
}

variable "vm_disk_size_gb" {
  description = "VM disk size in GB"
  type        = number
  default     = 30
}

variable "registry_disk_size_gb" {
  description = "Boot disk size in GB for the registry VM (holds the Docker registry data)"
  type        = number
  default     = 200
}

variable "devbox_ram_mb" {
  description = "VM dedicated RAM in MB for the devbox VM"
  type        = number
  default     = 8192
}

variable "devbox_cores" {
  description = "VM vCPU cores for the devbox VM"
  type        = number
  default     = 12
}

variable "devbox_disk_size_gb" {
  description = "Boot disk size in GB for the devbox VM"
  type        = number
  default     = 200
}

variable "vm_ram_mb" {
  description = "VM dedicated RAM in MB"
  type        = number
  default     = 1024
}

variable "vm_cores" {
  description = "VM vCPU cores"
  type        = number
  default     = 2
}

variable "vm_tags" {
  description = "Tags applied to all infra VMs"
  type        = list(string)
  default     = ["infra"]
}

# VM networking
variable "vm_bridge" {
  description = "LAN bridge for the VM network"
  type        = string
  default     = "vmbr2"
}

variable "vm_subnet_mask" {
  description = "Netmask for the VM static IPs"
  type        = string
  default     = "24"
}

variable "vm_gateway" {
  description = "Default gateway for the VMs"
  type        = string
  default     = "192.168.1.254"
}

# VM admin account (cloud-init user_account; the guest hostname is set to the VM name by PVE)
variable "vm_admin_user" {
  description = "Admin username created in each VM via cloud-init"
  type        = string
  default     = "kakwa"
}

variable "vm_authorized_keys" {
  description = "SSH public keys for the admin user"
  type        = list(string)
  default = [
    "ecdsa-sha2-nistp384 AAAA"
  ]
}

# DNS VMs (names are also used as the guest hostnames)
variable "dns_vms" {
  description = "DNS VM identities (name is also used as the guest hostname)"
  type = list(object({
    name  = string
    vm_id = number
    ip    = string
  }))
  default = [
    {
      name  = "dns1"
      vm_id = 100
      ip    = "192.168.1.24"
    },
    {
      name  = "dns2"
      vm_id = 105
      ip    = "192.168.1.26"
    },
  ]
}

variable "dns_vip" {
  description = "Virtual IP reserved for the DNS nodes (keepalived); clients keep resolving dns.<zone> to it"
  type        = string
  default     = "192.168.1.25"
}

variable "dns_upstream_servers" {
  description = "Upstream DNS servers used by the DNS VMs themselves"
  type        = list(string)
  default     = ["192.168.1.254"]
}

# LDAP VMs (names are also used as the guest hostnames)
variable "ldap_vms" {
  description = "LDAP VM identities (name is also used as the guest hostname)"
  type = list(object({
    name  = string
    vm_id = number
    ip    = string
    dns   = list(string)
  }))
  default = [
    {
      name  = "ldap1"
      vm_id = 101
      ip    = "192.168.1.15"
      # Point at the DNS VIP.
      dns = ["192.168.1.25"]
    },
    {
      name  = "ldap2"
      vm_id = 106
      ip    = "192.168.1.16"
      # Point at the DNS VIP.
      dns = ["192.168.1.25"]
    },
  ]
}

# RFC 2136 DNS updates to the DNS VMs' BIND (TSIG).
variable "dns_update_server" {
  description = "DNS server for RFC 2136 updates (the primary DNS VM; switch to the DNS VIP once keepalived is up)"
  type        = string
  default     = ""
}

variable "dns_update_port" {
  description = "Port for RFC 2136 updates (BIND listens on 53)"
  type        = number
  default     = 53
}

variable "dns_tsig_key_name" {
  description = "TSIG key name for RFC 2136 (a trailing dot is added if missing)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "dns_tsig_key_algorithm" {
  description = "TSIG algorithm for RFC 2136"
  type        = string
  default     = "hmac-sha512"
}

variable "dns_tsig_key_secret" {
  description = "TSIG key secret (base64); adopted/generated by the ansible secretgen plugin (dns_tsig_secret)"
  type        = string
  default     = ""
  sensitive   = true
}

variable "dns_zone" {
  description = "DNS zone for the infra host names (trailing dot included)"
  type        = string
  default     = "int.kakwalab.ovh."
}

# Ansible master VM
variable "ansible_master_vm" {
  description = "Ansible master VM identity (name is also used as the guest hostname)"
  type = object({
    name  = string
    vm_id = number
    ip    = string
    dns   = list(string)
  })
  default = {
    name  = "ansible-master"
    vm_id = 102
    ip    = "192.168.1.35"
    dns   = ["192.168.1.25"]
  }
}

variable "registry_vm" {
  description = "Registry VM identity (name is also used as the guest hostname)"
  type = object({
    name  = string
    vm_id = number
    ip    = string
    dns   = list(string)
  })
  default = {
    name  = "registry"
    vm_id = 103
    ip    = "192.168.1.36"
    dns   = ["192.168.1.25"]
  }
}

variable "devbox_vm" {
  description = "Devbox VM identity (name is also used as the guest hostname)"
  type = object({
    name  = string
    vm_id = number
    ip    = string
    dns   = list(string)
  })
  default = {
    name  = "devbox"
    vm_id = 104
    ip    = "192.168.1.37"
    dns   = ["192.168.1.25"]
  }
}

# SSH host/user certificate workflow (see ssh_cert.tf)
variable "ssh_host_ca_private_key_path" {
  description = "Path to the SSH host CA private key used to sign guest host keys; it stays on the workstation and is never uploaded"
  type        = string
  default     = "ssh_cas/ssh_host_ca"
}

variable "ssh_host_ca_public_key_file" {
  description = "Path to the SSH host CA public key (rendered into each guest's user-data for reference)"
  type        = string
  default     = "ssh_cas/ssh_host_ca.pub"
}

variable "ssh_user_ca_public_key_file" {
  description = "Path to the SSH user CA public key (guests trust user certificates signed by this CA)"
  type        = string
  default     = "ssh_cas/ssh_user_ca.pub"
}

variable "ssh_user_certificate_principals" {
  description = "Principals allowed for SSH user-certificate authentication; defaults to [var.vm_admin_user]"
  type        = list(string)
  default     = []
}

variable "guest_host_key_path" {
  description = "Guest path of the SSH host public key that is fetched and signed"
  type        = string
  default     = "/etc/ssh/ssh_host_ed25519_key.pub"
}

variable "guest_host_cert_path" {
  description = "Guest path where the signed SSH host certificate is installed (sshd picks up <hostkey>-cert.pub automatically)"
  type        = string
  default     = "/etc/ssh/ssh_host_ed25519_key-cert.pub"
}

variable "guest_user_ca_path" {
  description = "Guest path where the SSH user CA public key is installed (TrustedUserCAKeys)"
  type        = string
  default     = "/etc/ssh/ssh_user_ca.pub"
}

variable "host_certificate_validity" {
  description = "ssh-keygen validity interval for the signed host certificates (e.g. -1h:+52w); changing it re-signs and re-publishes every certificate"
  type        = string
  default     = "-1h:+7d"
}

variable "guest_agent_ready_max_retries" {
  description = "Number of retries when waiting for the QEMU guest agent to become ready"
  type        = number
  default     = 60
}

variable "guest_agent_ready_retry_interval_seconds" {
  description = "Seconds to wait between guest-agent readiness retries"
  type        = number
  default     = 5
}

variable "guest_agent_file_read_max_retries" {
  description = "Number of retries when reading files from the guest via the QEMU guest agent"
  type        = number
  default     = 60
}

variable "guest_agent_file_read_retry_interval_seconds" {
  description = "Seconds to wait between guest-agent file-read retries"
  type        = number
  default     = 5
}

variable "guest_agent_file_write_max_retries" {
  description = "Number of retries when writing files to the guest via the QEMU guest agent"
  type        = number
  default     = 20
}

variable "guest_agent_file_write_retry_interval_seconds" {
  description = "Seconds to wait between guest-agent file-write retries"
  type        = number
  default     = 3
}
