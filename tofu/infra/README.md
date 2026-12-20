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

## Manual Connection

```bash
export VM_IP=192.168.1.16
export LOGIN_USER=kakwa

# Mint a short-lived user certificate signed by the user CA (principal must match the target user).
rm -f ./tmp_ssh_cert ./tmp_ssh_cert.pub ./tmp_ssh_cert-cert.pub
ssh-keygen -N '' -f ./tmp_ssh_cert -C "user-tmp-cert"
ssh-keygen -s ./ssh_cas/ssh_user_ca -I "$LOGIN_USER" -n "$LOGIN_USER" -V +60m ./tmp_ssh_cert

# Trust the host CA for this VM so the host certificate is accepted without a yes/no prompt.
printf '@cert-authority %s %s\n' "$VM_IP" "$(cat ./ssh_cas/ssh_host_ca.pub)" > known_hosts

ssh -o UserKnownHostsFile=./known_hosts -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes \
  -i ./tmp_ssh_cert "${LOGIN_USER}@${VM_IP}"
```
