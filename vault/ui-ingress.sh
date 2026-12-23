#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if ! kubectl --context kind-pizzaro -n vault get secret vault-ui-tls >/dev/null 2>&1; then
  mkdir -p "$root/.sw/tmp"
  tmp=$(mktemp -d "$root/.sw/tmp/vault-ui.XXXXXX")
  trap 'rm -rf -- "$tmp"' EXIT
  (umask 077; openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
    -keyout "$tmp/tls.key" -out "$tmp/tls.crt" -subj "/CN=vault.pizzaro.localhost" \
    -addext "subjectAltName=DNS:vault.pizzaro.localhost" 2>/dev/null)
  kubectl --context kind-pizzaro -n vault create secret tls vault-ui-tls \
    --cert="$tmp/tls.crt" --key="$tmp/tls.key" >/dev/null
fi
kubectl --context kind-pizzaro apply -f "$root/infra/vault/ingress.yaml"
