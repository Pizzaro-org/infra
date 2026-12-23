"""Create local S3 secrets without placing credentials in files or argv."""
import base64
import json
import secrets
import subprocess

kubectl = ["kubectl", "--context", "kind-pizzaro", "-n", "pizzaro"]
gateway = "seaweedfs-identities"

def read(name):
    raw = subprocess.check_output(kubectl + ["get", "secret", name, "--ignore-not-found", "-o", "json"])
    return {k: base64.b64decode(v).decode() for k, v in json.loads(raw)["data"].items()} if raw else None

def create(name, values):
    obj = {"apiVersion": "v1", "kind": "Secret", "metadata": {"name": name}, "stringData": values}
    subprocess.run(kubectl + ["create", "-f", "-"], input=json.dumps(obj).encode(), check=True)

existing = read(gateway)
identities = []
for role, bucket in [("files", "pizzaro-files"), ("backups", "pizzaro-postgres-backups")]:
    name = "pizzaro-s3-" + role
    data = read(name)
    if not data:
        if existing:
            raise SystemExit("Restore missing secret " + name)
        data = {"AWS_ACCESS_KEY_ID": secrets.token_hex(10), "AWS_SECRET_ACCESS_KEY": secrets.token_hex(24)}
        create(name, data)
    identities.append({"name": role, "credentials": [{"accessKey": data["AWS_ACCESS_KEY_ID"],
        "secretKey": data["AWS_SECRET_ACCESS_KEY"]}], "actions": [a + ":" + bucket for a in ("Read", "Write", "List")]})
config = {"identities": identities}
if not existing:
    create(gateway, {"seaweedfs_s3_config": json.dumps(config)})
elif json.loads(existing["seaweedfs_s3_config"]) != config:
    raise SystemExit("Gateway credentials differ. Check existing secrets before proceeding.")
