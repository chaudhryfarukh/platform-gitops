#!/usr/bin/env bash
# Render every add-on Application in gitops/root with the values Argo CD would
# pass it, then validate the output with kubeconform and the cluster-wide
# Kyverno policy. Catches values that the upstream chart rejects or renders
# into invalid or inadmissible objects before Argo CD does.
#
#   scripts/render-addons.sh <environment>
#
# Charts come from their Helm repositories. Set ADDON_CHART_DIR to a directory
# of unpacked charts (one per Application name) to render offline instead.
set -euo pipefail

env=${1:?usage: render-addons.sh <environment>}
root=$(cd "$(dirname "$0")/.." && pwd)
out="$root/build/addons/$env"
k8s_version=${K8S_VERSION:-1.35.0}
python=${PYTHON:-python3}
rm -rf "$out" && mkdir -p "$out"

# name, namespace, repo URL, chart, version; one line per chart-based app.
# Writes each app's valuesObject next to the output.
apps=$("$python" - "$root/gitops/root/values.yaml" "$root/gitops/root/values-$env.yaml" "$out" <<'PY'
import sys, yaml
base, env, out = yaml.safe_load(open(sys.argv[1])), yaml.safe_load(open(sys.argv[2])), sys.argv[3]
for name, app in base["apps"].items():
    if "chart" not in app:
        continue
    vo = env.get("apps", {}).get(name, {}).get("valuesObject", {})
    with open(f"{out}/{name}.values-object.yaml", "w") as f:
        yaml.safe_dump(vo, f)
    print(name, app["namespace"], app["repoURL"], app["chart"], app["version"])
PY
)

while read -r name namespace repo chart version; do
  args=(--namespace "$namespace" --kube-version "$k8s_version" --include-crds
        --api-versions monitoring.coreos.com/v1 --api-versions monitoring.coreos.com/v1/ServiceMonitor
        --api-versions cert-manager.io/v1 --api-versions cert-manager.io/v1/Certificate)
  for f in "$root/gitops/platform/$name/values.yaml" "$root/gitops/platform/$name/values-$env.yaml"; do
    [[ -f $f ]] && args+=(-f "$f")
  done
  args+=(-f "$out/$name.values-object.yaml")

  if [[ -n ${ADDON_CHART_DIR:-} ]]; then
    helm template "$name" "$ADDON_CHART_DIR/$name" "${args[@]}" > "$out/$name.yaml"
  else
    helm template "$name" "$chart" --repo "$repo" --version "$version" "${args[@]}" > "$out/$name.yaml"
  fi
  echo "$env: rendered $name $version"
done <<< "$apps"

rm -f "$out"/*.values-object.yaml
# Some upstream CRDs have no published JSON schema; those objects are skipped
# rather than failed.
kubeconform -strict -summary -ignore-missing-schemas \
  -kubernetes-version "$k8s_version" \
  -schema-location default \
  -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
  "$out"/*.yaml

# disallow-latest-tag applies to every namespace, so every add-on has to pass
# it as rendered, or Kyverno would block its next sync.
resources=()
for f in "$out"/*.yaml; do resources+=(--resource "$f"); done
kyverno apply "$root/policies/disallow-latest-tag.yaml" "${resources[@]}" --remove-color \
  --crd-paths "$root/policies/tests/crds/rollout.yaml"
