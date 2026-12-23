#!/usr/bin/env bash
set -euo pipefail
dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
k() { kubectl --context kind-pizzaro -n pizzaro "$@"; }
# Require the registry secret to be ready before updating Applications.
k wait secretstore/vault-ghcr --for=condition=Ready --timeout=90s
k wait externalsecret/ghcr-pull --for=condition=Ready --timeout=90s
[[ "$(k get secret ghcr-pull -o jsonpath='{.type}')" == kubernetes.io/dockerconfigjson ]]
for name in catalog-service order-service user-service auth-service notification-service media-service frontend; do
  kubectl --context kind-pizzaro -n argocd get application "$name" >/dev/null
done
for name in catalog-service order-service user-service auth-service notification-service media-service frontend; do
  kubectl --context kind-pizzaro apply -f "$dir/apps/$name.yaml"
done
