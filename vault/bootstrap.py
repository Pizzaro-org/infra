#!/usr/bin/env python3
"""Bootstrap local Vault and import only ghcr.io Docker auth. Run from project root."""
import argparse
import base64
import http.client
import json
import os
from pathlib import Path
import socket
import ssl
import subprocess
import sys
import time

ROOT = Path("/home/gimad/Pizzaro")
LOCAL = ROOT / ".vault-local"
K = ["kubectl", "--context", "kind-pizzaro", "-n", "vault"]
NAME = "vault.vault.svc"

def kubectl(*args):
    return subprocess.check_output(K + list(args), stderr=subprocess.DEVNULL)

def save(data):
    LOCAL.mkdir(mode=0o700, exist_ok=True)
    st = LOCAL.lstat()
    if not LOCAL.is_dir() or LOCAL.is_symlink() or st.st_uid != os.getuid() or st.st_mode & 0o077:
        raise RuntimeError("Unsafe local directory")
    fd = os.open(LOCAL / "init.pending", os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f)
        f.flush()
        os.fsync(f.fileno())
    os.link(LOCAL / "init.pending", LOCAL / "init.json")
    (LOCAL / "init.pending").unlink()
    fd = os.open(LOCAL, os.O_RDONLY | os.O_DIRECTORY)
    os.fsync(fd)
    os.close(fd)

class Connection(http.client.HTTPSConnection):
    def connect(self):
        sock = socket.create_connection(("127.0.0.1", 18200), timeout=15)
        self.sock = self._context.wrap_socket(sock, server_hostname=NAME)

def ghcr_auth(manual):
    if manual:
        import getpass
        username = input("GHCR username: ")
        password = getpass.getpass("GHCR token: ")
        return base64.b64encode((username + ":" + password).encode()).decode()
    import shutil
    config_dir = Path(os.environ.get("DOCKER_CONFIG", str(Path.home() / ".docker")))
    config = json.loads((config_dir / "config.json").read_text())
    auths = config.get("auths", {})
    for host in ("ghcr.io", "https://ghcr.io"):
        value = auths.get(host, {}).get("auth")
        if value:
            return value
    helpers = config.get("credHelpers", {})
    helper = helpers.get("ghcr.io") or helpers.get("https://ghcr.io") or config.get("credsStore")
    if not helper:
        helper = next((h for h in ("pass", "secretservice") if shutil.which("docker-credential-" + h)), None)
    if not helper or not all(c.isalnum() or c in "_-" for c in helper):
        raise RuntimeError("GHCR credential helper unavailable")
    for host in ("ghcr.io", "https://ghcr.io"):
        result = subprocess.run(["docker-credential-" + helper, "get"], input=host.encode(),
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        if result.returncode == 0:
            credential = json.loads(result.stdout)
            return base64.b64encode((credential["Username"] + ":" + credential["Secret"]).encode()).decode()
    raise RuntimeError("GHCR credential unavailable")

def main():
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
        token = None
        def request(method, path, body=None):
            conn = Connection(NAME, context=ctx, timeout=20)
            headers = {"Content-Type": "application/json"}
            if token:
                headers["X-Vault-Token"] = token
            conn.request(method, "/v1/" + path, body=None if body is None else json.dumps(body), headers=headers)
            res = conn.getresponse()
            status, raw = res.status, res.read()
            conn.close()
            if status >= 400:
                raise RuntimeError("Vault request failed: " + path + " status " + str(status))
            return json.loads(raw) if raw else {}
        initialized = request("GET", "sys/init")["initialized"]
        if not initialized:
            if LOCAL.exists():
                raise RuntimeError("Local recovery directory exists; inspect safely before initialization")
            # Create directory before initialization to verify local storage permissions.
            LOCAL.mkdir(mode=0o700)
            result = request("PUT", "sys/init", {"secret_shares": 1, "secret_threshold": 1})
            save(result)
        st = LOCAL.lstat()
        if LOCAL.is_symlink() or st.st_uid != os.getuid() or st.st_mode & 0o077:
            raise RuntimeError("Unsafe local directory")
        fd = os.open(LOCAL / "init.json", os.O_RDONLY | os.O_NOFOLLOW)
        with os.fdopen(fd) as f:
            st = os.fstat(f.fileno())
            if st.st_uid != os.getuid() or st.st_mode & 0o077:
                raise RuntimeError("Unsafe recovery file")
            recovery = json.load(f)
        key = recovery["keys_base64"][0]
        request("PUT", "sys/unseal", {"key": key})
        token = recovery["root_token"]
        mounts = request("GET", "sys/mounts")["data"]
        if "pizzaro/" not in mounts:
            request("POST", "sys/mounts/pizzaro", {"type": "kv", "options": {"version": "2"}})
        elif mounts["pizzaro/"]["type"] != "kv" or mounts["pizzaro/"].get("options", {}).get("version") != "2":
            raise RuntimeError("Unexpected pizzaro mount")
        auth = request("GET", "sys/auth")["data"]
        if "kubernetes/" not in auth:
            request("POST", "sys/auth/kubernetes", {"type": "kubernetes"})
        elif auth["kubernetes/"]["type"] != "kubernetes":
            raise RuntimeError("Unexpected auth mount")
        sa = kubectl("get", "pod", "vault-0", "-o", "jsonpath={.spec.serviceAccountName}").decode()
        if not sa:
            raise RuntimeError("Vault service account unavailable")
        binding = {"apiVersion": "rbac.authorization.k8s.io/v1", "kind": "ClusterRoleBinding",
                   "metadata": {"name": "pizzaro-vault-token-reviewer"},
                   "roleRef": {"apiGroup": "rbac.authorization.k8s.io", "kind": "ClusterRole", "name": "system:auth-delegator"},
                   "subjects": [{"kind": "ServiceAccount", "name": sa, "namespace": "vault"}]}
        subprocess.run(K + ["apply", "-f", "-"], input=json.dumps(binding).encode(), check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        request("POST", "auth/kubernetes/config", {"kubernetes_host": "https://kubernetes.default.svc:443"})
        request("PUT", "sys/policies/acl/vault-ghcr", {"policy": 'path "pizzaro/data/registry/ghcr" { capabilities = ["read"] }'})
        request("POST", "auth/kubernetes/role/vault-ghcr", {
            "bound_service_account_names": ["vault-ghcr"],
            "bound_service_account_namespaces": ["pizzaro"],
            "audience": "vault", "token_policies": ["vault-ghcr"], "token_ttl": "1h"})
        print("Vault bootstrap completed.")
        if "--import-ghcr" in sys.argv or "--manual-ghcr" in sys.argv:
            auth_value = ghcr_auth("--manual-ghcr" in sys.argv)
            dockerconfig = json.dumps({"auths": {"ghcr.io": {"auth": auth_value}}}, separators=(",", ":"))
            request("POST", "pizzaro/data/registry/ghcr", {"data": {"dockerconfigjson": dockerconfig}})
            print("GHCR import completed.")
    finally:
        forward.terminate()
        forward.wait(timeout=10)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(allow_abbrev=False, description="Bootstrap Vault and optionally import GHCR credentials.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--import-ghcr", action="store_true", help="Import the configured GHCR credential")
    mode.add_argument("--manual-ghcr", action="store_true", help="Prompt securely for a GHCR credential")
    parser.parse_args()
    try:
        main()
    except Exception:
        raise SystemExit("Vault bootstrap failed. Check configuration and recovery files securely.")
