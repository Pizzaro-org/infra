# Vault-backed GHCR image pulls

Install Vault with `bash infra/vault/install.sh` and run `python3 infra/vault/bootstrap.py` from the project root. The bootstrap command initializes Vault on first use and unseals an existing instance with the protected local recovery file on subsequent runs. Keep `.vault-local` private and backed up securely.

Install ESO with `bash infra/external-secrets/install.sh`. Copy the public CA with `bash infra/external-secrets/ca.sh`, then apply `kubectl --context kind-pizzaro apply -f infra/external-secrets/ghcr.yaml`.

To import GHCR credentials interactively, run `python3 infra/vault/bootstrap.py --manual-ghcr` from the project root. Enter a GitHub username and a token with package read access at the prompts. The command writes the Docker configuration to Vault. It does not require a Docker credential helper. The optional `--import-ghcr` mode reads the existing Docker credential configuration or helper.

Check readiness with `kubectl --context kind-pizzaro -n pizzaro get secretstore vault-ghcr` and `kubectl --context kind-pizzaro -n pizzaro get externalsecret ghcr-pull`. Never print the generated Secret. Once both are Ready, run `bash infra/argocd/migrate-image-pull-secrets.sh` to update the seven Applications.
