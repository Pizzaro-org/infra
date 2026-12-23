#!/usr/bin/env bash
set -euo pipefail

infra_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project_dir="$(cd "$infra_dir/.." && pwd)"
export HELM_CACHE_HOME="$project_dir/.sw/helm-cache"
export HELM_CONFIG_HOME="$project_dir/.sw/helm-config"
export HELM_DATA_HOME="$project_dir/.sw/helm-data"
export TMPDIR="$project_dir/.sw/tmp"
mkdir -p "$HELM_CACHE_HOME" "$HELM_CONFIG_HOME" "$HELM_DATA_HOME" "$TMPDIR"

image="docker.io/haproxytech/kubernetes-ingress:3.4.4"
if ! docker image inspect "$image" >/dev/null 2>&1; then
  docker pull --platform linux/amd64 "$image"
fi
docker save --platform linux/amd64 "$image" | \
  docker exec -i pizzaro-control-plane ctr -n k8s.io images import --platform linux/amd64 -

helm upgrade --install haproxy kubernetes-ingress \
  --repo https://haproxytech.github.io/helm-charts --version 1.58.3 \
  --kube-context kind-pizzaro -n haproxy-controller --create-namespace \
  -f "$infra_dir/haproxy/values.yaml" --wait --timeout 5m
