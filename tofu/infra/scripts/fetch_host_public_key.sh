#!/bin/sh
set -eu

# fetch_host_public_key.sh - read the guest's SSH host public key through the
# Proxmox qemu-guest-agent file-read API and store it locally.
# Invoked by OpenTofu (null_resource.fetch_host_public_key local-exec).
#
# Usage: fetch_host_public_key.sh AGENT_BASE TOKEN_FILE OUT_PATH GUEST_KEY_PATH MAX_RETRIES RETRY_INTERVAL
#
#   AGENT_BASE      guest-agent API base URL (…/api2/json/nodes/<node>/qemu/<vmid>/agent)
#   TOKEN_FILE      file holding the infra API token secret (only the secret
#                   UUID; the full "infra@pve!token=<secret>" form is built here)
#   OUT_PATH        local file the public key is written to
#   GUEST_KEY_PATH  guest path of the host public key
#   MAX_RETRIES     number of read attempts
#   RETRY_INTERVAL  seconds between attempts
#
# The API token is read from the token file and passed via curl's header on
# this machine only; it never appears in the OpenTofu command text or state.

agent_base=$1
token_file=$2
out_path=$3
guest_key_path=$4
max_retries=$5
retry_interval=$6

test -s "$token_file"
PVE_TOKEN="infra@pve!token=$(cat "$token_file")"

mkdir -p "$(dirname "$out_path")"

# file-read returns the raw file content in JSON (this PVE version does not
# base64-encode it), so extract .data.content verbatim.
attempt=1
while [ "$attempt" -le "$max_retries" ]; do
  if curl -sfk -H "Authorization: PVEAPIToken=$PVE_TOKEN" \
    "$agent_base/file-read?file=$guest_key_path" |
    python3 -c 'import json,sys; c=json.load(sys.stdin)["data"]["content"]; sys.stdout.write(c if c.endswith("\n") else c+"\n")' \
    >"$out_path" && [ -s "$out_path" ]; then
    echo "[fetch-host-key] guest host public key stored at $out_path"
    exit 0
  fi
  echo "[fetch-host-key] attempt $attempt/$max_retries failed; retrying in ${retry_interval}s..." >&2
  rm -f "$out_path"
  sleep "$retry_interval"
  attempt=$((attempt + 1))
done

echo "[fetch-host-key] giving up after $max_retries attempts" >&2
exit 1
