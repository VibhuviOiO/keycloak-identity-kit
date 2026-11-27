# High availability

![People and access](screenshots/people.png)

The kit includes an HA blueprint, not a tested HA deployment.

```text
TLS load balancer
  ├── Keycloak 1
  ├── Keycloak 2
  ├── Identity Console 1
  └── Identity Console 2
        │
   managed Postgres primary/standby
   shared Valkey
```

Requirements:

- managed Postgres with automatic failover/PITR;
- shared Valkey for rate limits;
- external Infinispan/DNS_PING for Keycloak;
- sticky sessions at the proxy;
- tested node/DB failover.

Do not promise an SLA until the drill passes.
