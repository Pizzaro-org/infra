#!/usr/bin/env bash
set -euo pipefail
kubectl --context kind-pizzaro -n pizzaro port-forward --address 127.0.0.1 svc/mailpit 8025:8025 &
mail=$!
trap 'kill "$mail" 2>/dev/null || true' EXIT
kubectl --context kind-pizzaro -n haproxy-controller port-forward --address 127.0.0.1 svc/haproxy 3100:80
