# Container App

## Purpose

The shared Container App deployment pattern hosts web applications, APIs,
publisher and worker process types.

## Runtime patterns

| Type | Ingress | Current scaling |
| --- | --- | --- |
| Customer/Staff Web | Public HTTPS | 0/1 minimum cold/warm |
| Internal APIs | Internal app ingress | 0/1 minimum cold/warm |
| Publisher | None | 0 |
| Worker | None | 0 |
| Bootstrap | Manual job | Runs only on invocation |

## Deployment

Each app has a Bicep module under `infra/apps`.
Images use a mutable tag fallback or an immutable digest supplied by release.
One active revision is retained.
Public web app deployments preserve existing custom-domain bindings. Optional
prototype DNS and managed-certificate lifecycle details are in the
[public DNS runbook](public-dns.md). Cloudflare setup was checked live, but
record creation and the managed-certificate lifecycle are not yet live-validated.

Registry pulls use a dedicated pull identity.
The app identity is separate from the registry pull and Service Bus scaler identities.

## Startup

Web/API startup includes configuration validation, migrations where applicable,
health registration and middleware assembly.

Worker startup validates background feature settings and may disable processing
entirely.

Container startup should not require public credentials. Azure SQL and Blob use
managed identities.

## Scaling

| Mode | Web/API minimum | API maximum | Web maximum |
| --- | --- | --- | --- |
| Cold | 0 | 2 | 1 |
| Warm | 1 | 3 | 2 |

Publisher and worker are configured to scale by Service Bus queue depth and
to zero at idle; live behavior remains unvalidated. Cold mode does not
explicitly configure health probes, although Azure defaults may apply.

## Authentication

- User traffic: Entra or session actor
- Workload SQL/Blob/Service Bus: managed identity
- Registry pull: dedicated pull identity
- Platform KEDA scaler: dedicated scaler identity

Identity settings use lifecycle `None` where the app container must not use
the pull or scaler identity.

## Health

- Liveness probes: `/health/live`, every 30 seconds
- Readiness probes: `/health/ready`, every 10 seconds
- Cold mode does not explicitly configure probes; Azure defaults may apply
- Mortgage API readiness queries its repository, including SQL when SQL-backed;
  its liveness and the other HTTP apps' readiness do not query SQL

## Logging

All HTTP apps log route, status, duration and trace context.
Workers log processing and exceptions.
Container console logs are sent to the shared Log Analytics workspace.

## Alerting

The optional 5xx log alert is disabled unless `alertEmail` is set.
Production needs separate alerts for replica availability, latency, dependency
failure, queue age, dead letters and security anomalies.

## Cost

- Warm replicas are continuous compute
- Cold replicas can incur cold starts but reduce idle compute
- CPU/memory allocation
- Shared environment
- Ingestion and alerting
- Private data dependencies

## Production changes

- Use warm capacity or retained scale rules based on objectives
- Segregate environment or workload profiles
- Verify private origins and WAF
- Add complete health, synthetic journey and replica alerts
- Use immutable image digests
- Define rollback and staged rollout

