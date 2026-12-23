#!/usr/bin/env bash
set -euo pipefail
umask 077

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
tmp="$(mktemp -d "$root/infra/mailpit/.tls.XXXXXX")"
trap 'rm -f "$tmp"/{tls.key,tls.crt,ca.crt}; rmdir "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

secret="$(kubectl --context kind-pizzaro -n pizzaro get secret mailpit-tls --ignore-not-found -o name)"
if [[ -z "$secret" ]]; then
  openssl req -x509 -newkey rsa:2048 -sha256 -nodes -days 365 \
    -keyout "$tmp/tls.key" -out "$tmp/tls.crt" \
    -subj "/CN=mailpit" \
    -addext "subjectAltName=DNS:mailpit,DNS:mailpit.pizzaro.svc" \
    -addext "basicConstraints=critical,CA:TRUE" >/dev/null 2>&1
  kubectl --context kind-pizzaro -n pizzaro create secret tls mailpit-tls \
    --cert="$tmp/tls.crt" --key="$tmp/tls.key" >/dev/null
fi

kubectl --context kind-pizzaro -n pizzaro get secret mailpit-tls \
  -o 'jsonpath={.data.tls\.crt}' | base64 --decode > "$tmp/ca.crt"
openssl x509 -in "$tmp/ca.crt" -noout >/dev/null
kubectl --context kind-pizzaro -n pizzaro create configmap mailpit-ca \
  --from-file=ca.crt="$tmp/ca.crt" --dry-run=client -o yaml | \
  kubectl --context kind-pizzaro -n pizzaro apply -f - >/dev/null
