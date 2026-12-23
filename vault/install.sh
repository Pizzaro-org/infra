#!/usr/bin/env bash
set -euo pipefail
umask 077
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
CHART="$ROOT/.helm/vault"
VALUES="$ROOT/infra/vault/values.yaml"
TMP=$(mktemp -d "$ROOT/.vault-tmp.XXXXXX")
trap 'rm -rf -- "$TMP"' EXIT
if [[ ! -f "$CHART/Chart.yaml" ]]; then
  helm pull vault --repo https://helm.releases.hashicorp.com --version 0.30.0 --untar --untardir "$TMP"
  mkdir -p "$ROOT/.helm"
  mv "$TMP/vault" "$CHART"
fi
grep -qx 'version: 0.30.0' "$CHART/Chart.yaml"
kubectl --context kind-pizzaro create namespace vault --dry-run=client -o yaml | kubectl --context kind-pizzaro apply -f -
if ! kubectl --context kind-pizzaro -n vault get secret vault-tls >/dev/null 2>&1; then
  openssl req -x509 -newkey rsa:3072 -nodes -keyout "$TMP/ca.key" -out "$TMP/ca.crt" -days 3650 -subj '/CN=Pizzaro Vault CA' >/dev/null 2>&1
  openssl req -new -newkey rsa:3072 -nodes -keyout "$TMP/tls.key" -out "$TMP/tls.csr" -subj '/CN=vault.vault.svc' >/dev/null 2>&1
  printf '%s\n' 'subjectAltName=DNS:vault,DNS:vault.vault,DNS:vault.vault.svc,DNS:vault.vault.svc.cluster.local,DNS:localhost,IP:127.0.0.1' 'extendedKeyUsage=serverAuth' > "$TMP/extensions"
  openssl x509 -req -in "$TMP/tls.csr" -CA "$TMP/ca.crt" -CAkey "$TMP/ca.key" -CAcreateserial -out "$TMP/tls.crt" -days 365 -extfile "$TMP/extensions" >/dev/null 2>&1
  kubectl --context kind-pizzaro -n vault create secret generic vault-tls --from-file=ca.crt="$TMP/ca.crt" --from-file=tls.crt="$TMP/tls.crt" --from-file=tls.key="$TMP/tls.key" >/dev/null
fi
docker pull --platform linux/amd64 hashicorp/vault:1.19.0
docker save -o "$TMP/vault-image.tar" hashicorp/vault:1.19.0
if ! kind load image-archive "$TMP/vault-image.tar" --name pizzaro; then
  # Some Docker stores export an incomplete multi-platform archive.
  python3 - "$TMP" <<'PY'
import json, pathlib, sys, urllib.request, tarfile, io
root=pathlib.Path(sys.argv[1])
repo="hashicorp/vault"
def fetch(url, headers=None):
 return urllib.request.urlopen(urllib.request.Request(url, headers=headers or {}), timeout=90)
with fetch("https://auth.docker.io/token?service=registry.docker.io&scope=repository:hashicorp/vault:pull") as r:
 token=json.load(r)["token"]
headers={"Authorization":"Bearer "+token,"Accept":"application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json"}
base="https://registry-1.docker.io/v2/"+repo
with fetch(base+"/manifests/1.19.0",headers) as r:
 index=json.load(r)
entry=next(m for m in index["manifests"] if m.get("platform",{}).get("os")=="linux" and m.get("platform",{}).get("architecture")=="amd64")
with fetch(base+"/manifests/"+entry["digest"],headers) as r:
 raw=r.read()
import hashlib
assert "sha256:"+hashlib.sha256(raw).hexdigest()==entry["digest"]
manifest=json.loads(raw)
with tarfile.open(root/"vault-oci.tar","w") as tar:
 def add(name,data):
  info=tarfile.TarInfo(name); info.size=len(data); tar.addfile(info,io.BytesIO(data))
 add("oci-layout",b'{"imageLayoutVersion":"1.0.0"}')
 entry["annotations"]={"io.containerd.image.name":"docker.io/hashicorp/vault:1.19.0","org.opencontainers.image.ref.name":"docker.io/hashicorp/vault:1.19.0"}
 add("index.json",json.dumps({"schemaVersion":2,"manifests":[entry]}).encode())
 add("blobs/sha256/"+entry["digest"].split(":")[1],raw)
 for desc in [manifest["config"]]+manifest["layers"]:
  digest=desc["digest"]
  path=root/"blob"
  with fetch(base+"/blobs/"+digest,headers) as r, path.open("wb") as out:
   import shutil
   shutil.copyfileobj(r,out)
  assert hashlib.sha256(path.read_bytes()).hexdigest()==digest.split(":")[1]
  tar.add(path,arcname="blobs/sha256/"+digest.split(":")[1],recursive=False)
  path.unlink()
PY
  kind load image-archive "$TMP/vault-oci.tar" --name pizzaro
fi
helm upgrade --install vault "$CHART" --namespace vault --kube-context kind-pizzaro -f "$VALUES"
