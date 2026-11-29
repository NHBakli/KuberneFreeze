#!/usr/bin/env bash
# Writes .kube/<cluster>-oidc.yaml: kubectl authenticates through dex (kubelogin
# opens the browser, Keycloak login), RBAC follows the user's groups.
# Requires the admin kubeconfig fetched by Ansible (for the cluster CA) and
# the tunnel of scripts/tunnel.sh.
# Usage: scripts/kubeconfig-oidc.sh <cluster>
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cluster=${1:?usage: $0 <cluster>}
admin="$root/.kube/$cluster-admin.yaml"
out="$root/.kube/$cluster-oidc.yaml"

[[ -f "$admin" ]] || { echo "missing $admin: run the Ansible provisioning first" >&2; exit 1; }

domain=$(python3 -c '
import sys, yaml
print(yaml.safe_load(open(sys.argv[1]))["CLUSTER_DOMAIN"])
' "$root/clusters/$cluster.yaml")
ca=$(python3 -c '
import sys, yaml
print(yaml.safe_load(open(sys.argv[1]))["clusters"][0]["cluster"]["certificate-authority-data"])
' "$admin")

umask 077
cat >"$out" <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: $cluster
    cluster:
      server: https://127.0.0.1:6443
      certificate-authority-data: $ca
users:
  - name: oidc
    user:
      exec:
        apiVersion: client.authentication.k8s.io/v1
        command: kubectl
        args:
          - oidc-login
          - get-token
          - --oidc-issuer-url=https://dex.$domain
          - --oidc-client-id=kubernetes
          - --oidc-extra-scope=email
          - --oidc-extra-scope=profile
          - --oidc-extra-scope=groups
          - --oidc-pkce-method=S256
        interactiveMode: IfAvailable
contexts:
  - name: $cluster-oidc
    context:
      cluster: $cluster
      user: oidc
current-context: $cluster-oidc
EOF
echo "written $out"
echo "usage: export KUBECONFIG=$out && kubectl get nodes"
