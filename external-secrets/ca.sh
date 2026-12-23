#!/usr/bin/env bash
set -euo pipefail
# Copy only the public CA certificate into the application namespace.
kubectl --context kind-pizzaro -n vault get secret vault-tls -o jsonpath='{.data.ca\.crt}' | \
  base64 -d | kubectl --context kind-pizzaro -n pizzaro create configmap vault-ghcr-ca --from-file=ca.crt=/dev/stdin --dry-run=client -o yaml | \
  kubectl --context kind-pizzaro -n pizzaro apply -f -
