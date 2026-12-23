#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
k() { kubectl --context kind-pizzaro -n pizzaro "$@"; }
h() { helm --kube-context kind-pizzaro -n pizzaro "$@"; }
load_image() {
  docker save --platform linux/amd64 "$1" | docker exec -i pizzaro-control-plane ctr -n k8s.io images import --platform linux/amd64 -
}

version=0.3.0
cache="$PWD/.pizzaro-cache"
mkdir -p "$cache"
chart="$cache/application-$version.tgz"
if [[ ! -f "$chart" ]]; then
  gh=gh
  if [[ -x .tools/gh ]]; then
    gh="$PWD/.tools/gh"
    export GH_CONFIG_DIR="$PWD/.tools/gh-config" GH_NO_UPDATE_NOTIFIER=1
  fi
  "$gh" release download "v$version" --repo Pizzaro-org/application-chart --pattern "application-$version.tgz" --dir "$cache"
fi
echo "964f8c9fba981732aae6b8fc704cd3c83ff4aef2b2261ce06c896a27593c6319  $chart" | sha256sum -c -
k get node pizzaro-control-plane >/dev/null
bash infra/haproxy/install.sh
k wait cluster/pizzaro-postgres --for=condition=Ready --timeout=180s
k rollout status deployment/seaweedfs-all-in-one --timeout=180s
bash infra/scripts/schema.sh
python3 infra/scripts/provision.py
bash infra/mailpit/tls.sh
smtp=axllent/mailpit:v1.27.8
docker image inspect "$smtp" >/dev/null 2>&1 || docker pull "$smtp"
load_image "$smtp"
k apply -f infra/mailpit/deployment.yaml -f infra/mailpit/service.yaml
k rollout status deploy/mailpit --timeout=120s
k apply -f infra/mailpit/ingress.yaml

for name in catalog-service order-service user-service auth-service notification-service media-service frontend; do
  dir=$name
  values="$dir/values.yaml"
  image=$(awk '/^image:/{print $2}' "$values")
  h template "$name" "$chart" -f "$values" >/dev/null
  if [[ "$image" == "pizzaro/$name:"* && "${image##*:}" =~ ^[0-9a-f]{12}$ ]]; then
    rev=${image##*:}
    git -C "$dir" merge-base --is-ancestor "$rev" HEAD
    if ! docker image inspect "$image" >/dev/null 2>&1; then
      if [[ "$name" == frontend ]]; then
        git -C "$dir" archive "$rev:frontend" | docker build -t "$image" -f .Dockerfile -
      else
        git -C "$dir" archive "$rev" | docker build -t "$image" -
      fi
    fi
  elif [[ "$image" =~ ^ghcr\.io/pizzaro-org/${name}:sha-[0-9a-f]{40}$ ]]; then
    if ! docker image inspect "$image" >/dev/null 2>&1; then
      docker pull --platform linux/amd64 "$image"
    fi
  else
    echo "Unsupported image for $name: $image" >&2
    exit 1
  fi
  load_image "$image"
  managed=$(kubectl --context kind-pizzaro -n argocd get application "$name" --ignore-not-found -o name)
  if [[ -n "$managed" ]]; then
    echo "Skipping Helm upgrade for $name (managed by Argo CD)"
  else
    h upgrade --install "$name" "$chart" -f "$values" --wait --timeout 180s
  fi
done
bash infra/haproxy/access.sh
