#!/usr/bin/env bash
set -euo pipefail

create_credentials() {
  local secret_name="$1" username="$2" password
  if kubectl --context kind-pizzaro -n pizzaro get secret "$secret_name" >/dev/null 2>&1; then
    printf 'Keeping existing secret %s\n' "$secret_name"
    return
  fi
  password="$(openssl rand -hex 32)"
  kubectl --context kind-pizzaro -n pizzaro create secret generic "$secret_name" \
    --type=kubernetes.io/basic-auth \
    --from-literal=username="$username" --from-literal=password="$password"
}

create_credentials catalog-db-credentials catalog_app
create_credentials orders-db-credentials orders_app
create_credentials users-db-credentials users_app
create_credentials auth-db-credentials auth_app
