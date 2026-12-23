# Local PostgreSQL

CloudNativePG runs one PostgreSQL instance with a 5 GiB persistent volume in
the existing `pizzaro` namespace. The catalog, orders, users and auth databases have
separate login roles and Kubernetes basic-auth secrets.

After installing CloudNativePG with the Database CRD, create credentials and
apply the resources from the infra directory:

```bash
bash postgresql/create-secrets.sh
kubectl --context kind-pizzaro apply -f postgresql/cluster.yaml
kubectl --context kind-pizzaro apply -f postgresql/orders-database.yaml
kubectl --context kind-pizzaro apply -f postgresql/databases.yaml
kubectl --context kind-pizzaro -n pizzaro wait cluster/pizzaro-postgres --for=condition=Ready --timeout=300s
kubectl --context kind-pizzaro -n pizzaro get databases.postgresql.cnpg.io orders users auth
```

The read/write service is `pizzaro-postgres-rw.pizzaro.svc:5432`. Use
`catalog-db-credentials` for catalog and `orders-db-credentials` for orders, `users-db-credentials` for users, and `auth-db-credentials` for auth.
The script preserves existing secrets on subsequent runs. Store and distribute
credentials through Kubernetes secrets; never commit passwords. One instance
provides no failover.
