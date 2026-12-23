#!/usr/bin/env bash
set -euo pipefail

infra_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
project_dir="$(cd "$infra_dir/.." && pwd)"
export HELM_CACHE_HOME="$project_dir/.sw/helm-cache"
export HELM_CONFIG_HOME="$project_dir/.sw/helm-config"
export HELM_DATA_HOME="$project_dir/.sw/helm-data"
export TMPDIR="$project_dir/.sw/tmp"
mkdir -p "$HELM_CACHE_HOME" "$HELM_CONFIG_HOME" "$HELM_DATA_HOME" "$TMPDIR"

chart_repo="https://argoproj.github.io/argo-helm"
chart_version="7.8.26"
values="$infra_dir/argocd/values.yaml"

# Load every image rendered by this chart into the local kind node.
mapfile -t images < <(helm template argocd argo-cd --repo "$chart_repo" --version "$chart_version" \
  --namespace argocd -f "$values" | sed -nE 's/^[[:space:]]*image: "?([^" ]+)"?$/\1/p' | sort -u)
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

helm upgrade --install argocd argo-cd --repo "$chart_repo" --version "$chart_version" \
  --kube-context kind-pizzaro -n argocd --create-namespace \
  -f "$values" --wait --timeout 10m

# Keep the local TLS key outside Git.
tls_dir="$project_dir/.sw/argocd-tls"
mkdir -p "$tls_dir"
if [[ ! -s "$tls_dir/tls.crt" || ! -s "$tls_dir/tls.key" ]]; then
  (umask 077; openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
    -keyout "$tls_dir/tls.key" -out "$tls_dir/tls.crt" \
    -subj "/CN=argocd.pizzaro.localhost" \
    -addext "subjectAltName=DNS:argocd.pizzaro.localhost" 2>/dev/null)
fi
kubectl --context kind-pizzaro -n argocd create secret tls argocd-ingress-tls \
  --cert="$tls_dir/tls.crt" --key="$tls_dir/tls.key" --dry-run=client -o yaml | \
  kubectl --context kind-pizzaro apply -f -
kubectl --context kind-pizzaro apply -f "$infra_dir/argocd/ingress.yaml"
