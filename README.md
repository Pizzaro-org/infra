# Pizzaro infrastructure

Local development on kind-pizzaro in the existing pizzaro namespace. Run commands from this repository root.

- [CloudNativePG and databases](postgresql/README.md)
- [SeaweedFS S3 storage](seaweedfs/README.md)

## Local application stack

Use the existing Ubuntu Kind cluster `pizzaro` and namespace `pizzaro`. The deployment script expects an amd64 Docker node named pizzaro-control-plane. Install Docker, kubectl, Helm, GitHub CLI with private repository access, openssl and Python 3. Clone the six service repositories, infra and [frontend](https://github.com/Pizzaro-org/frontend) as siblings.

1. Prepare CloudNativePG and SeaweedFS using the guides above. Wait until the four database resources are usable (catalog is bootstrapped by the cluster).
2. Run `bash dev/deploy.sh` from infra. It checks the chart archive digest, initializes empty databases from service migrations, creates missing secrets, starts Mailpit and installs seven Helm releases. Existing application tables are preserved. Later database changes need separate migrations.
3. Run `bash dev/access.sh` in a terminal for [the site](http://localhost:3100) and [Mailpit](http://localhost:8025). Stop that process to close local access. Mailpit retains development messages in memory and does not deliver external email. Its local TLS certificate is valid for one year.

The [application chart](https://github.com/Pizzaro-org/application-chart/releases) has its own release cycle. Update the version and archive SHA-256 in dev/deploy.sh together. Each application team owns its values.yaml and pins an image tag to a source commit available in that repository. On a cache miss the script builds that commit using git archive. Use a new tag for every code change.

The local SMTP sink accepts arbitrary SMTP credentials and its UI is private to the development network. Never expose it publicly. Credentials and user accounts are not copied from Compose. There is no default administrator.

## Local HTTP ingress

HAProxy uses the `haproxy` Ingress class for local development only. Access is HTTP on localhost through `dev/access.sh`. The existing Kind cluster has no extraPortMappings, so the script forwards the HAProxy service to port 3100. The frontend domain routes `/` and `/api` to the frontend. Mailpit remains available through its separate local port forward. Go services are not published through ingress.
