# Pizzaro infrastructure

Local development on kind-pizzaro in the existing pizzaro namespace. Run commands from this repository root.

- [CloudNativePG and databases](postgresql/README.md)
- [SeaweedFS S3 storage](seaweedfs/README.md)

## Local application stack

Use the existing Ubuntu Kind cluster `pizzaro` and namespace `pizzaro`. The deployment script expects an amd64 Docker node named pizzaro-control-plane. Install Docker, kubectl, Helm, GitHub CLI with private repository access, openssl and Python 3. Clone the six service repositories, infra and [frontend](https://github.com/Pizzaro-org/frontend) as siblings.

1. Prepare CloudNativePG and SeaweedFS using the guides above. Wait until the four database resources are usable (catalog is bootstrapped by the cluster).
2. Run `bash scripts/deploy.sh` from infra. It checks the chart archive digest, initializes empty databases from service migrations, creates missing secrets, starts Mailpit and installs seven Helm releases. Existing application tables are preserved. Later database changes need separate migrations.
3. Deployment starts the local proxy through `haproxy/access.sh`. Open [the site](http://pizzaro.localhost) and [Mailpit](http://mail.pizzaro.localhost). Run `bash haproxy/access.sh` to start the proxy again. Mailpit retains development messages in memory and does not deliver external email. Its local TLS certificate is valid for one year.

The [application chart](https://github.com/Pizzaro-org/application-chart/releases) has its own release cycle. Update the version and archive SHA-256 in scripts/deploy.sh together. Each application team owns its values.yaml. The script supports local `pizzaro/<name>:<12-hex-commit>` tags and published `ghcr.io/pizzaro-org/<name>:sha-<40-hex-commit>` tags. On a cache miss it builds the local commit with git archive or pulls the published amd64 image. It imports the image into the kind node before deciding whether to skip the Helm upgrade for an Argo CD managed application.

For private GHCR packages, authenticate Docker locally with a credential that has package read access. Supply the token on standard input to `docker login ghcr.io --username <github-user> --password-stdin` using your secure credential manager. Do not put tokens in files committed to Git. You can pre-load a published image with `docker pull --platform linux/amd64 <image>` followed by `docker save --platform linux/amd64 <image> | docker exec -i pizzaro-control-plane ctr -n k8s.io images import --platform linux/amd64 -`. This does not sync an Argo CD application. Docker login and node image loading are separate from Kubernetes imagePullSecrets, which are needed if kubelets must pull private images directly.

The local SMTP sink accepts arbitrary SMTP credentials and its UI is private to the development network. Never expose it publicly. Credentials and user accounts are not copied from Compose. There is no default administrator.

## Local ingress

HAProxy uses the `haproxy` Ingress class for local development. The local proxy forwards HTTP traffic to the cluster and passes port 443 through TCP. Trusted TLS is not configured yet. The frontend domain routes `/` and `/api` to the frontend. Mailpit uses its own local domain. Go services are not published directly.
