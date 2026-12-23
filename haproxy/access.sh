#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "$0")" && pwd)"
config="$script_dir/tcp.cfg"
hash="$(sha256sum "$config" | cut -d ' ' -f 1)"
name=pizzaro-edge
owner=pizzaro-infra-haproxy
if docker container inspect "$name" >/dev/null 2>&1; then
    existing_owner="$(docker container inspect --format '{{ index .Config.Labels "pizzaro.owner" }}' "$name")"
    if [[ "$existing_owner" != "$owner" ]]; then
        echo "Container $name belongs to another owner" >&2
        exit 1
    fi
    existing_hash="$(docker container inspect --format '{{ index .Config.Labels "pizzaro.config-hash" }}' "$name")"
    if [[ "$existing_hash" == "$hash" ]]; then
        if [[ "$(docker container inspect --format '{{ .State.Running }}' "$name")" != true ]]; then
            docker start "$name"
        fi
        exit 0
    fi
    docker rm -f "$name"
fi
docker run -d --name "$name" --restart unless-stopped --network kind \
    --label "pizzaro.owner=$owner" --label "pizzaro.config-hash=$hash" \
    -p 127.0.0.1:80:8080 -p 127.0.0.1:443:8443 \
    -v "$config:/usr/local/etc/haproxy/haproxy.cfg:ro" haproxy:3.2-alpine
