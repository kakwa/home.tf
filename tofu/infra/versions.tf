# PVE infra VMs (DNS + LDAP).
#
# Provider note: bpg/proxmox is pinned to the plugin-framework release used by
# the ssh_host_keys/proxmox example (0.126.0), which provides
# proxmox_cloudinit_bootstrap for the NoCloud seed-ISO bootstrap flow.
terraform {
  required_version = ">= 1.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "= 0.126.0"
    }
    local = {
      source = "hashicorp/local"
    }
    # null_resource for the SSH host certificate provisioning steps (see ssh_cert.tf)
    null = {
      source = "hashicorp/null"
    }
    # RFC 2136 dynamic updates with TSIG (see dns.tf)
    dns = {
      source  = "hashicorp/dns"
      version = "~> 3.4"
    }
  }
}

# Authenticated with the "infra" pool API token (see ansible/pve_pools/).
# The token file holds only the secret UUID; the provider expects the full
# "user@realm!token=secret" form.
provider "proxmox" {
  endpoint  = var.pve_endpoint
  username  = "infra@pve"
  api_token = join("", ["infra@pve!token=", trimspace(file(var.pve_infra_token_file))])
  insecure  = true
}

# The single dns/ldap VMs became for_each resources over the dns_vms/ldap_vms
# lists. Keep the existing instances (vmid 100, 101) in state — updated in
# place (rename + IP change), not destroyed and recreated.
moved {
  from = proxmox_virtual_environment_vm.dns
  to   = proxmox_virtual_environment_vm.dns["dns1"]
}

moved {
  from = proxmox_virtual_environment_vm.ldap
  to   = proxmox_virtual_environment_vm.ldap["ldap1"]
}
