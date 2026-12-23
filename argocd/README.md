# Argo CD applications

The AppProject in `apps/project.yaml` restricts deployments to the `pizzaro`
namespace in the local cluster. Only Deployments, Services and Ingresses
are allowed. Cluster-scoped resources are denied.

Each application renders the shared chart at tag `v0.2.0` using
`values.yaml` from its own repository's `main` branch. Sync is manual.
Automatic sync, pruning and namespace creation are disabled. Existing
infrastructure and secrets remain independently managed.

## Repository access

All eight repositories were public when configured. Argo CD can read
their HTTPS URLs without credentials. Check repository visibility if
access fails or changes.

For a private repository, create a unique Ed25519 deploy key, register
its public key on that repository with write access disabled, and store
the private key in an Argo CD repository Secret in `argocd`. The Secret
must carry the label `argocd.argoproj.io/secret-type: repository` and
contain `type: git`, the repository `url`, and `sshPrivateKey`.
Use the same SSH URL in the Application and AppProject. Verify GitHub's
SSH host keys against its published fingerprints before trusting them.
GitHub also supports SSH over port 443 at `ssh.github.com`.
Keep private keys out of Git, logs and shell history.

## Image access

For private GHCR images, provision a Kubernetes image pull Secret of
type `kubernetes.io/dockerconfigjson` in `pizzaro` using a credential
with package read access. Attach it to the application Pods through
supported chart values or the service account used by the Pods.
The current chart disables automatic service account token mounting.
Check the chart's image naming and pull-secret support before switching
images to GHCR. Do not commit credentials or generated Secrets.

## Operation

Install Argo CD and provision the namespace, application Secrets and
required infrastructure separately. Review the project and application
manifests before applying them to the `kind-pizzaro` context. Inspect
the rendered diff in Argo CD before manually syncing each application.
Existing resources with the same names may be adopted on sync.
