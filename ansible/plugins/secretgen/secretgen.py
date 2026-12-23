"""Create function for the strangsible_secret lookup plugin (home.tf).

Generates missing secrets with the lengths the old password lookups used.
Plain runs generate into the gitignored strangsible-secrets.yml (0600); the
plugin finds this module automatically in the secretgen directory next to the
lookup plugin. Strangsible-managed runs store generated secrets server-side
instead.

dns_tsig_secret is special: the key is live in BIND and proxmox, so the
generator adopts the value in tofu/infra/dns.auto.tfvars.json
(dns_tsig_key_secret) when present; only when the file holds no secret does it
generate a fresh 64-byte base64 key (hmac-sha512) and merge it into that file
(plain local runs only — STRANGSIBLE_LOCAL set). The ovh_dns_* API tokens are
credentials and not generated. The pve_pools_<user>_password secrets (the
Proxmox pool user passwords, dynamic per-pool names) are generated too, with
the length from LENGTH_PATTERNS; the pve_pools_<user>_token secrets are NOT
generated here — PVE generates them at token creation and the role stores them
via the lookup plugin's store= option.
"""

import base64
import json
import os
import re
import secrets
import string
from pathlib import Path

# Secret name -> generated value length (matching the old password lookups).
LENGTHS = {
    "openldap_admin_password": 24,
    "openldap_breakglass_password": 24,
    "openldap_ssh_ldap_readonly_password": 24,
    "docker_registry_password": 24,
    "docker_registry_http_secret": 64,
    "llama_bearer_key": 32,
}

# Dynamic secret names cannot be listed in LENGTHS; names matching these
# patterns get the pattern's length.
LENGTH_PATTERNS = (
    # pve_pools_<user>_password — the old lookup('password', ...) used 24.
    (re.compile(r"^pve_pools_[A-Za-z0-9_-]+_password$"), 24),
)

DEFAULT_LENGTH = 32

# home.tf/tofu/infra/dns.auto.tfvars.json, relative to this file.
TSIG_TFVARS = Path(__file__).resolve().parents[3] / "tofu" / "infra" / "dns.auto.tfvars.json"


def generate(name):
    """Return a fresh random value for ``name`` (ascii_letters + digits)."""
    if name == "dns_tsig_secret":
        return _tsig_secret()
    length = LENGTHS.get(name)
    if length is None:
        length = next(
            (pat_len for pattern, pat_len in LENGTH_PATTERNS if pattern.match(name)),
            DEFAULT_LENGTH,
        )
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(length))


def _tsig_secret():
    """Adopt the tfvars TSIG secret, or generate one and sync the file.

    An existing dns_tsig_key_secret is adopted as-is so seeding the store
    never rotates the live key. With no secret in the file, a fresh 64-byte
    base64 key is generated and merged into dns.auto.tfvars.json so tofu
    pushes the same value; the merge only happens on plain local runs
    (STRANGSIBLE_LOCAL set) — under strangsible or a remote API the value is
    returned and tfvars must be synced by hand.
    """
    try:
        data = json.loads(TSIG_TFVARS.read_text()) if TSIG_TFVARS.is_file() else {}
    except (OSError, json.JSONDecodeError):
        data = {}
    secret = data.get("dns_tsig_key_secret") or ""
    if secret:
        return secret
    value = base64.b64encode(secrets.token_bytes(64)).decode()
    if os.environ.get("STRANGSIBLE_LOCAL") and TSIG_TFVARS.parent.is_dir():
        data["dns_tsig_key_secret"] = value
        TSIG_TFVARS.write_text(json.dumps(data, indent=2) + "\n")
    return value
