#!/usr/bin/env python3
"""Issue a short-lived Vault token for KV metadata only. Run from project root."""
import base64
import json
import os
from pathlib import Path
import socket
import ssl
import subprocess
import time

from bootstrap import Connection, K, LOCAL, NAME, kubectl

POLICY = "pizzaro-kv-metadata-viewer"
RULES = '''path "pizzaro/metadata" { capabilities = ["list"] }
path "pizzaro/metadata/*" { capabilities = ["read", "list"] }
'''

def main():
    token_path = LOCAL / "ui-metadata-token"
    if token_path.exists() or token_path.is_symlink():
        raise RuntimeError("Token file already exists")
    st = LOCAL.lstat()
    if LOCAL.is_symlink() or st.st_uid != os.getuid() or st.st_mode & 0o077:
        raise RuntimeError("Unsafe recovery directory")
    fd = os.open(LOCAL / "init.json", os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd) as f:
        st = os.fstat(f.fileno())
        if st.st_uid != os.getuid() or st.st_mode & 0o077:
            raise RuntimeError("Unsafe recovery file")
        root = json.load(f)["root_token"]
    ca = base64.b64decode(kubectl("get", "secret", "vault-tls", "-o", "jsonpath={.data.ca\\.crt}")).decode()
    ctx = ssl.create_default_context(cadata=ca)
    forward = subprocess.Popen(K + ["port-forward", "--address=127.0.0.1", "pod/vault-0", "18200:8200"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(60):
            if forward.poll() is not None:
                raise RuntimeError("Port forward failed")
            try:
                with socket.create_connection(("127.0.0.1", 18200), timeout=1):
                    break
            except OSError:
                time.sleep(1)
        else:
            raise RuntimeError("Port forward timeout")
        def request(method, path, body=None):
            conn = Connection(NAME, context=ctx, timeout=20)
            conn.request(method, "/v1/" + path, body=None if body is None else json.dumps(body),
                         headers={"X-Vault-Token": root, "Content-Type": "application/json"})
            response = conn.getresponse()
            raw = response.read()
            status = response.status
            conn.close()
            if status >= 400:
                raise RuntimeError("Vault request failed")
            return json.loads(raw) if raw else {}
        policies = request("GET", "sys/policies/acl/" + POLICY) if POLICY in request("LIST", "sys/policies/acl")["data"]["keys"] else None
        if policies:
            if policies["data"]["policy"].strip() != RULES.strip():
                raise RuntimeError("Existing policy differs")
        else:
            request("PUT", "sys/policies/acl/" + POLICY, {"policy": RULES})
        result = request("POST", "auth/token/create", {"policies": [POLICY], "no_default_policy": True,
                         "ttl": "15m", "explicit_max_ttl": "15m", "renewable": False,
                         "display_name": "pizzaro-kv-metadata-viewer"})
        path = LOCAL / "ui-metadata-token"
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(result["auth"]["client_token"] + "\n")
        print("15-minute metadata token saved to .vault-local/ui-metadata-token")
    finally:
        forward.terminate()
        forward.wait(timeout=10)

if __name__ == "__main__":
    try:
        main()
    except Exception:
        raise SystemExit("Token issuance failed. Check Vault and the protected local file securely.")
