# Cold and warm deployment modes

The Bicep application modules support `deploymentMode` values `cold` and
`warm`. This is a prototype capacity choice, not a service-level guarantee.

| Setting | Cold | Warm |
| --- | --- | --- |
| Web/API minimum replicas | 0 | 1 |
| Web maximum | 1 | 2 |
| API maximum | 2 | 3 |
| Explicit Bicep liveness/readiness probes | Not configured | Configured when enabled |
| Expected trade-off | Lower idle app compute; cold-start delay | Continuous app compute; fewer app cold starts |

Azure may apply platform defaults when explicit probes are absent. Mortgage
API readiness checks its repository, including SQL when SQL-backed; other
web/API readiness checks do not prove their dependencies are available. See
[health checks](HEALTH_CHECKS.md).

Warm apps do not guarantee warm SQL, zero latency, availability or a complete
customer journey. Cold-start and SQL-resume times have not been established by
representative measurements. Queue-driven workers and the manually triggered
bootstrap job have separate scaling settings. SQL free allowance exhaustion
can make a database unavailable independently of app mode.

The prototype workflows use the app modules' cold defaults; they do not
provide a supported one-click mode switch. The Bicep options are not evidence
that a warm deployment or a change back to cold has been validated. For a
manually managed deployment, first verify all parameters, identities, images,
migration order, deployment-stack ownership and consequences, including later
reconciliation restoring the cold defaults. Do not deploy the example
parameters unchanged. See [advanced deployment](azure-advanced-deployment.md).

Compare actual consumption in Cost Management. Warm compute, SQL, private
endpoints, registry, logs, alerts and other resources can incur charges;
budgets do not cap them. Production capacity must be chosen from measured load
and agreed availability, recovery and cost objectives.
