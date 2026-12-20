#!/bin/sh
set -eu

# publish_host_certificate.sh - publish the signed host certificate into the
# guest through the Proxmox qemu-guest-agent file-write API, then read it back
# and verify the sha256 digest before declaring success.
# Invoked by OpenTofu (null_resource.publish_host_certificate local-exec).
#
# Usage: publish_host_certificate.sh GUEST_CERT_PATH CERT_FILE AGENT_BASE TOKEN_FILE MAX_RETRIES RETRY_INTERVAL
#
#   GUEST_CERT_PATH  destination path inside the guest
#   CERT_FILE        local signed certificate file
#   AGENT_BASE       guest-agent API base URL (…/qemu/<vmid>/agent)
#   TOKEN_FILE       file holding the infra API token secret (see fetch script)
#   MAX_RETRIES      number of write attempts
#   RETRY_INTERVAL   seconds between attempts
#
# The API token is read from the token file and never appears in the OpenTofu
# command text or state.
# NOTE: this PVE version does NOT honor `encode=1` on file-write — the payload
# is written to the guest verbatim — so the certificate is sent urlencoded and
# the write is verified by reading the file back and comparing sha256 digests.

guest_cert_path=$1
cert_file=$2
agent_base=$3
token_file=$4
max_retries=$5
retry_interval=$6

test -s "$token_file"
PVE_TOKEN="infra@pve!token=$(cat "$token_file")"

test -s "$cert_file"
expected=$(sha256sum "$cert_file" | cut -d' ' -f1)

attempt=1
while [ "$attempt" -le "$max_retries" ]; do
  written=0
  if curl -sfk -X POST \
    -H "Authorization: PVEAPIToken=$PVE_TOKEN" \
    --data-urlencode "file=$guest_cert_path" \
    --data-urlencode "content@$cert_file" \
    "$agent_base/file-write"; then
    written=1
  fi
  if [ "$written" -eq 1 ]; then
    # Read the file back through the same API channel and verify it
    # byte-for-byte before declaring success.
    actual=$(curl -sfk -H "Authorization: PVEAPIToken=$PVE_TOKEN" \
      "$agent_base/file-read?file=$guest_cert_path" |
      python3 -c 'import json,sys,hashlib; print(hashlib.sha256(json.load(sys.stdin)["data"]["content"].encode()).hexdigest())' 2>/dev/null || true)
    if [ "$actual" = "$expected" ]; then
      echo "[publish-host-cert] certificate published and verified (sha256 $expected)"
      exit 0
    fi
    echo "[publish-host-cert] attempt $attempt/$max_retries: guest file sha256 '$actual' != expected '$expected'; retrying..." >&2
  else
    echo "[publish-host-cert] attempt $attempt/$max_retries failed; retrying in ${retry_interval}s..." >&2
  fi
  sleep "$retry_interval"
  attempt=$((attempt + 1))
done

echo "[publish-host-cert] giving up after $max_retries attempts" >&2
exit 1
