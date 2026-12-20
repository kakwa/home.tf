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

```
export VM_IP=192.168.1.16

rm -f ./tmp_ssh_cert
ssh-keygen -N '' -f ./tmp_ssh_cert -C "user-tmp-cert"
ssh-keygen -s ./ssh_cas/ssh_user_ca -I alice -n debian -V +60m ./tmp_ssh_cert

printf '@cert-authority %s %s\n' "$VM_IP" "$(cat ./ssh_cas/ssh_user_ca.pub)" > known_hosts\n
ssh -o UserKnownHostsFile=./known_hosts \\n    -i ./tmp_ssh_cert \\n    ${LOGIN_USER}@${VM_IP}
```
