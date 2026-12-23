#!/usr/bin/env python3
"""Create missing development service secrets in the local Pizzaro cluster."""
import json
import secrets
import subprocess
import sys
from urllib.parse import quote

KUBECTL = ["kubectl", "--context", "kind-pizzaro", "-n", "pizzaro"]
SERVICES = ("catalog", "order", "user", "auth", "media", "notification")
DATABASES = {"catalog": "catalog", "order": "orders", "user": "users", "auth": "auth"}


def run_kubectl(args, payload=None):
    result = subprocess.run(
        KUBECTL + args,
        input=json.dumps(payload) if payload is not None else None,
        text=True, capture_output=True, check=False,
    )
    if result.returncode:
        raise RuntimeError("Kubernetes operation failed")
    return result.stdout


def read_secret(name):
    raw = run_kubectl(["get", "secret", name, "--ignore-not-found", "-o", "json"])
    if not raw.strip():
        return None
    import base64
    return {
        key: base64.b64decode(value, validate=True).decode("utf-8")
        for key, value in json.loads(raw).get("data", {}).items()
    }


def create_secret(name, values):
    run_kubectl(["create", "-f", "-"], {
        "apiVersion": "v1", "kind": "Secret",
        "metadata": {"name": name, "namespace": "pizzaro"},
        "type": "Opaque", "stringData": values,
    })


def main():
    credentials = {}
    for database in DATABASES.values():
        entry = read_secret(database + "-db-credentials")
        if not entry or not entry.get("username") or not entry.get("password"):
            raise RuntimeError("Database credentials are missing")
        credentials[database] = entry

    tokens = {}
    for service in SERVICES:
        name = "app-" + service + "-service"
        existing = read_secret(name)
        if existing is not None:
            token = existing.get("SERVICE_TOKEN")
            if not token:
                raise RuntimeError("Existing service token is missing")
            tokens[service] = token
            continue
        token = secrets.token_hex(32)
        values = {"SERVICE_TOKEN": token}
        if service in DATABASES:
            database = DATABASES[service]
            entry = credentials[database]
            username = quote(entry["username"], safe="")
            password = quote(entry["password"], safe="")
            values["DATABASE_URL"] = (
                f"postgres://{username}:{password}@pizzaro-postgres-rw:5432/"
                f"{database}?sslmode=require"
            )
        if service == "auth":
            values["OTP_SECRET"] = secrets.token_hex(32)
        if service == "notification":
            values.update(EMAIL_USER="pizzaro@pizzaro.local",
                          EMAIL_PASS=secrets.token_hex(32),
                          EMAIL_HOST="mailpit", EMAIL_PORT="1025")
        create_secret(name, values)
        tokens[service] = token

    if read_secret("app-frontend") is None:
        values = {"NEXTAUTH_SECRET": secrets.token_hex(32)}
        values.update({service.upper() + "_SERVICE_TOKEN": tokens[service]
                       for service in SERVICES})
        create_secret("app-frontend", values)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, RuntimeError):
        sys.exit(1)
