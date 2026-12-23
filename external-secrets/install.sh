#!/usr/bin/env bash
set -euo pipefail

infra_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project_dir="$(cd "$infra_dir/.." && pwd)"
export HELM_CACHE_HOME="$project_dir/.sw/helm-cache"
export HELM_CONFIG_HOME="$project_dir/.sw/helm-config"
export HELM_DATA_HOME="$project_dir/.sw/helm-data"
export TMPDIR="$project_dir/.sw/tmp"
mkdir -p "$HELM_CACHE_HOME" "$HELM_CONFIG_HOME" "$HELM_DATA_HOME" "$TMPDIR"

repo="https://charts.external-secrets.io"
version="0.14.4"
values="$infra_dir/external-secrets/values.yaml"
mapfile -t images < <(helm template external-secrets external-secrets --repo "$repo" --version "$version" \
  --kube-context kind-pizzaro -n external-secrets -f "$values" | \
  sed -nE 's/^[[:space:]]*image: "?([^" ]+)"?$/\1/p' | sort -u)
if (("${#images[@]}" == 0)); then
  echo "No chart images found" >&2
  exit 1
fi
for image in "${images[@]}"; do
  if ! docker image inspect "$image" >/dev/null 2>&1; then
    docker pull --platform linux/amd64 "$image"
  fi
  docker save --platform linux/amd64 "$image" | \
    docker exec -i pizzaro-control-plane ctr -n k8s.io images import --platform linux/amd64 -
done
helm upgrade --install external-secrets external-secrets --repo "$repo" --version "$version" \
  --kube-context kind-pizzaro -n external-secrets --create-namespace \
  -f "$values" --wait --timeout 10m
