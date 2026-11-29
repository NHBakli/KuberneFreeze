#!/usr/bin/env bash
# Renders a platform component exactly like ArgoCD does.
# Usage: scripts/render.sh <cluster> <component-dir>
#   e.g. scripts/render.sh aws-perso platform/monitoring
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <cluster> <component-dir>" >&2
  exit 2
fi

root=$(cd "$(dirname "$0")/.." && pwd)
cluster_file="$root/clusters/$1.yaml"
component="$root/$2"

[[ -f "$cluster_file" ]] || { echo "missing $cluster_file" >&2; exit 1; }
[[ -f "$component/kustomization.yaml" ]] || { echo "no kustomization.yaml in $component" >&2; exit 1; }

# Export each KEY: value of the cluster file as ARGOCD_ENV_KEY.
while IFS='=' read -r key value; do
  export "ARGOCD_ENV_${key}=${value}"
done < <(python3 -c '
import sys, yaml
for k, v in yaml.safe_load(open(sys.argv[1])).items():
    print(f"{k}={v}")
' "$cluster_file")

# Work on a copy: the plugin edits files in place.
work=$(mktemp -d)
trap 'rm -r -- "$work"' EXIT
cp -r "$component/." "$work/"
cd "$work"
sh "$root/platform/argocd/files/kustomize-envsubst.sh"
