# Vault userpass login

The local setup creates a new userpass mount and a `pizzaro` user. It
reuses the metadata-only policy when its contents match and attaches the
Vault default policy for UI sessions. It does not modify existing users or
policies. Sessions have a 24-hour TTL and maximum TTL and can be renewed
within that lifetime. The password does not expire automatically.

From the project root, after Vault is initialized and unsealed, run
`python3 infra/vault/userpass.py`. This is a one-time setup. It refuses to
overwrite an existing userpass mount or password file. The generated password
is stored with mode 0600 at `.vault-local/ui-password`. Keep it private and
use it with username `pizzaro` on the Userpass login method at
https://vault.pizzaro.localhost/ui/. The method is listed in the UI without
authentication. Never commit the password or recovery files.
