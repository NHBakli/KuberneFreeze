#!/usr/bin/env bash
# Opens an SSM port forward localhost:6443 -> kube-1:6443 (the API server is
# not exposed on the Internet). Keep it running while you use kubectl.
# Usage: scripts/tunnel.sh <cluster>
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
inventory="$root/ansible/inventories/${1:?usage: $0 <cluster>}/hosts.yml"

read -r instance region < <(python3 -c '
import sys, yaml
inv = yaml.safe_load(open(sys.argv[1]))["all"]
server = inv["children"]["k3s_cluster"]["children"]["k3s_server"]["hosts"]
print(next(iter(server.values()))["ansible_host"], inv["vars"]["aws_region"])
' "$inventory")

echo "API server tunnel: https://127.0.0.1:6443 -> $instance (Ctrl-C to close)"
exec aws ssm start-session --region "$region" --target "$instance" \
  --document-name AWS-StartPortForwardingSession \
  --parameters portNumber=6443,localPortNumber=6443
