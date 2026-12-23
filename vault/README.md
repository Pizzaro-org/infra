# Local Vault UI

Vault remains initialized on its existing PVC. The local HAProxy ingress serves
https://vault.pizzaro.localhost/ui/ with a self-signed certificate and uses TLS
to Vault. The browser may warn about the local certificate. Vault authentication
is required.

From the project root, upgrade the existing release with the pinned local chart
and apply the ingress after preparing the values:

```bash
export HELM_CACHE_HOME="$PWD/.sw/helm-cache" HELM_CONFIG_HOME="$PWD/.sw/helm-config" HELM_DATA_HOME="$PWD/.sw/helm-data" TMPDIR="$PWD/.sw/tmp"
mkdir -p "$TMPDIR"
helm upgrade vault .helm/vault --kube-context kind-pizzaro -n vault -f infra/vault/values.yaml
bash infra/vault/ui-ingress.sh
```

The Vault StatefulSet uses OnDelete. If the Vault configuration changed, restart
only the Vault pod to reload it, keeping the PVC. Check that the existing Vault
is initialized before running the bootstrap script for unsealing:

```bash
kubectl --context kind-pizzaro -n vault delete pod vault-0
kubectl --context kind-pizzaro -n vault exec vault-0 -- vault status
python3 infra/vault/bootstrap.py
```

The bootstrap uses the protected local recovery file. Never initialize an
already initialized Vault. Check ESO readiness after unsealing.

For a 15-minute UI token limited to listing and reading KV metadata, run
`python3 infra/vault/metadata-token.py`. The token is written to
`.vault-local/ui-metadata-token` with mode 0600. Use it securely in the Vault
UI token login. It cannot read KV secret values. Remove the local token file
after use before issuing another token. Do not commit recovery or token files.
