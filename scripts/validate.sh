#!/usr/bin/env bash
# Renders every platform component like ArgoCD does, then validates the output:
#   - kubeconform (Kubernetes + CRD schemas from the datree catalog);
#   - no cluster placeholder left unreplaced.
# Usage: scripts/validate.sh [cluster]   (default: example)
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cluster=${1:-example}
out=$(mktemp -d)
trap 'rm -r -- "$out"' EXIT

placeholders=$(python3 -c '
import sys, yaml
print("|".join(yaml.safe_load(open(sys.argv[1])).keys()))
' "$root/clusters/$cluster.yaml")

status=0
for dir in "$root"/platform/*/; do
  name=$(basename "$dir")
  [[ -f "$dir/kustomization.yaml" ]] || continue
  if ! "$root/scripts/render.sh" "$cluster" "platform/$name" >"$out/$name.yaml" 2>"$out/$name.err"; then
    echo "FAIL render  $name"; sed 's/^/    /' "$out/$name.err"; status=1; continue
  fi
  if grep -nE "\\\$\\{($placeholders)\\}" "$out/$name.yaml"; then
    echo "FAIL placeholder left in $name"; status=1; continue
  fi
  if ! kubeconform -strict -summary -ignore-missing-schemas \
      -schema-location default \
      -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
      "$out/$name.yaml" >"$out/$name.kc" 2>&1; then
    echo "FAIL schema  $name"; grep -v "^Summary" "$out/$name.kc" | sed 's/^/    /'; status=1; continue
  fi
  echo "ok    $name ($(grep -c '^kind:' "$out/$name.yaml") objects)"
done
exit $status
