#!/usr/bin/env python3
"""Configure a new Vault userpass mount and metadata-only UI user."""
import base64
import json
import os
import secrets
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
    st = LOCAL.lstat()
    if LOCAL.is_symlink() or st.st_uid != os.getuid() or st.st_mode & 0o077:
        raise RuntimeError("Unsafe recovery directory")
    password_path = LOCAL / "ui-password"
    if password_path.exists() or password_path.is_symlink():
        raise RuntimeError("Password file already exists")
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
            raw, status = response.read(), response.status
            conn.close()
            if status >= 400:
                raise RuntimeError("Vault request failed")
            return json.loads(raw) if raw else {}
        mounts = request("GET", "sys/auth")["data"]
        if "userpass/" in mounts:
            raise RuntimeError("Userpass mount already exists")
        policies = request("LIST", "sys/policies/acl")["data"]["keys"]
        if POLICY in policies:
            existing = request("GET", "sys/policies/acl/" + POLICY)["data"]["policy"]
            if existing.strip() != RULES.strip():
                raise RuntimeError("Existing metadata policy differs")
        else:
            request("PUT", "sys/policies/acl/" + POLICY, {"policy": RULES})
        password = secrets.token_urlsafe(32)
        fd = os.open(password_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(password + "\n")
            f.flush()
            os.fsync(f.fileno())
        request("POST", "sys/auth/userpass", {"type": "userpass"})
        request("POST", "sys/auth/userpass/tune", {"listing_visibility": "unauth"})
        request("POST", "auth/userpass/users/pizzaro", {
            "password": password, "token_policies": [POLICY],
            "token_ttl": "24h", "token_max_ttl": "24h"})
        print("Vault userpass configured. Password saved to .vault-local/ui-password.")
    finally:
        forward.terminate()
        forward.wait(timeout=10)

if __name__ == "__main__":
    try:
        main()
    except Exception:
        raise SystemExit("Userpass setup failed. Inspect Vault configuration and protected local files securely.")
