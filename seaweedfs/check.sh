#!/usr/bin/env bash
set -euo pipefail
k() { kubectl --context kind-pizzaro -n pizzaro "$@"; }
endpoint=http://127.0.0.1:18333
k port-forward --address 127.0.0.1 svc/seaweedfs-all-in-one 18333:8333 >/dev/null &
forward=$!
dir=$(mktemp -d)
pending=0
cleanup() {
  if [[ $pending == 1 ]]; then s3 delete-object --bucket "$bucket" --key "$key" >/dev/null || echo "Check $bucket/$key" >&2; fi
  kill "$forward" 2>/dev/null || true
  rm -f "$dir"/{config,src,dst,error}; rmdir "$dir"
}
trap cleanup EXIT
for i in {1..30}; do
  kill -0 "$forward"
  curl -s -o /dev/null "$endpoint/" && break
  sleep 1
done
kill -0 "$forward"
export AWS_CONFIG_FILE="$dir/config" AWS_SHARED_CREDENTIALS_FILE=/dev/null AWS_EC2_METADATA_DISABLED=true AWS_PAGER=""
unset AWS_SESSION_TOKEN AWS_PROFILE
printf '[default]\nregion = us-east-1\ns3 =\n    addressing_style = path\n' > "$AWS_CONFIG_FILE"
s3() { aws --endpoint-url "$endpoint" s3api "$@"; }
key="healthcheck/$(openssl rand -hex 16)"
openssl rand 512 > "$dir/src"
for role in files backups; do
  bucket=pizzaro-files; other=pizzaro-postgres-backups
  if [[ $role == backups ]]; then bucket=pizzaro-postgres-backups; other=pizzaro-files; fi
  AWS_ACCESS_KEY_ID=$(k get secret "pizzaro-s3-$role" -o jsonpath='{.data.AWS_ACCESS_KEY_ID}' | base64 -d)
  AWS_SECRET_ACCESS_KEY=$(k get secret "pizzaro-s3-$role" -o jsonpath='{.data.AWS_SECRET_ACCESS_KEY}' | base64 -d)
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
  s3 head-bucket --bucket "$bucket"
  s3 put-object --bucket "$bucket" --key "$key" --body "$dir/src" >/dev/null
  pending=1
  s3 get-object --bucket "$bucket" --key "$key" "$dir/dst" >/dev/null
  cmp "$dir/src" "$dir/dst"
  s3 delete-object --bucket "$bucket" --key "$key" >/dev/null
  pending=0
  if s3 head-object --bucket "$bucket" --key "$key" 2>"$dir/error"; then exit 1; fi
  grep -q '404' "$dir/error"
  if s3 list-objects-v2 --bucket "$other" --max-keys 1 >/dev/null 2>"$dir/error"; then exit 1; fi
  grep -Eq 'AccessDenied|403' "$dir/error"
  echo "$bucket OK"
done
