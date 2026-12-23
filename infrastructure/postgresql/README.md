# Local PostgreSQL

CloudNativePG runs one PostgreSQL instance with a 5 GiB persistent volume in
the existing `pizzaro` namespace. The catalog and orders databases have
separate login roles and Kubernetes basic-auth secrets.

After installing CloudNativePG with the Database CRD, create credentials and
apply the resources from the repository root:

```bash
bash infrastructure/postgresql/create-secrets.sh
kubectl --context kind-pizzaro apply -f infrastructure/postgresql/cluster.yaml
kubectl --context kind-pizzaro apply -f infrastructure/postgresql/orders-database.yaml
kubectl --context kind-pizzaro -n pizzaro wait cluster/pizzaro-postgres --for=condition=Ready --timeout=300s
kubectl --context kind-pizzaro -n pizzaro get databases.postgresql.cnpg.io orders
```

The read/write service is `pizzaro-postgres-rw.pizzaro.svc:5432`. Use
`catalog-db-credentials` for catalog and `orders-db-credentials` for orders.
The script preserves existing secrets on subsequent runs. Store and distribute
credentials through Kubernetes secrets; never commit passwords. One instance
provides no failover.
