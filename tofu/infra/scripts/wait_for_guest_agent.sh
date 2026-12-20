#!/bin/sh
set -eu

# wait_for_guest_agent.sh - poll the Proxmox qemu-guest-agent info endpoint
# until the agent on the guest answers, or give up after MAX_RETRIES.
# Invoked by OpenTofu (null_resource.wait_for_guest_agent local-exec).
#
# Usage: wait_for_guest_agent.sh AGENT_BASE TOKEN_FILE MAX_RETRIES RETRY_INTERVAL
#
#   AGENT_BASE      guest-agent API base URL (…/api2/json/nodes/<node>/qemu/<vmid>/agent)
#   TOKEN_FILE      file holding the infra API token secret (only the secret
#                   UUID; the full "infra@pve!token=<secret>" form is built here)
#   MAX_RETRIES     number of readiness attempts
#   RETRY_INTERVAL  seconds between attempts
#
# The cloud-init bootstrap resource already waited for cloud-init to finish
# through the agent; this is a cheap safety net before the file operations.

agent_base=$1
token_file=$2
max_retries=$3
retry_interval=$4

test -s "$token_file"
PVE_TOKEN="infra@pve!token=$(cat "$token_file")"

attempt=1
while [ "$attempt" -le "$max_retries" ]; do
  if curl -sfk -H "Authorization: PVEAPIToken=$PVE_TOKEN" "$agent_base/info" >/dev/null; then
    echo "[wait-for-guest-agent] guest agent is ready"
    exit 0
  fi
  echo "[wait-for-guest-agent] attempt $attempt/$max_retries failed; retrying in ${retry_interval}s..." >&2
  sleep "$retry_interval"
  attempt=$((attempt + 1))
done

echo "[wait-for-guest-agent] giving up after $max_retries attempts" >&2
exit 1
