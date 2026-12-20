# Infra VMs (OpenTofu)

Provisions the `infra` pool VMs on Proxmox (`dns1`/`dns2`, `ldap1`/`ldap2`,
`ansible-master`, `registry`, `devbox`) from the Debian cloud image, with
SSH certificates.

# Prerequiste

## Proxmox API token

The provider authenticates as `infra@pve!token=<secret>`.

## SSH CAs

Pre-create the SSH CAs:

```bash
mkdir -p ssh_cas/
ssh-keygen -N '' -f ssh_cas/ssh_host_ca -C "infra-host-ca"
ssh-keygen -N '' -f ssh_cas/ssh_user_ca -C "infra-user-ca"
```

## Apply

```bash
tofu init
tofu plan
tofu apply
```
