# Source before running the playbooks directly with ansible-playbook:
#   source env.sh
#   ansible-playbook infra.yml
#
# Secrets use the strangsible_secret lookup plugin (plugins/lookup/):
#   lookup('strangsible_secret', 'dns_tsig_secret')
#   lookup('strangsible_secret', 'openldap_admin_password', create='secretgen:generate')
#
# Backends: STRANGSIBLE_URL+TOKEN (remote API) > STRANGSIBLE_LOCAL (local YAML
# file, default ./strangsible-secrets.yml, 0600 gitignored) > the worker's
# local server. create= finds modules in plugins/secretgen/ automatically.
# Under strangsible the worker injects the project itself; STRANGSIBLE_PROJECT
# below is the plain-run default. dns_tsig_secret is adopted from
# tofu/infra/dns.auto.tfvars.json or generated and synced there; the ovh_dns_*
# tokens are credentials, not generated.

export STRANGSIBLE_PROJECT=homelab
export STRANGSIBLE_LOCAL=true
