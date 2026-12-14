# ADR-0018: Use an Explicit Prototype Cost Bundle

- **Status:** Documented prototype choice
- **Recorded:** 2026-12-13
- **Relevant areas:** Platform, operations and project leadership

## Context

The Azure deployment is an occasionally used, fictional-data prototype. It
must remain inexpensive enough to create and operate for demonstrations, but
its price reductions must not be mistaken for production availability,
security or recoverability.

The repository documents several related cost choices, not just
scale-to-zero application replicas. These choices interact: for example,
limited probes do not provide an end-to-end service check, and Mortgage API
readiness still queries its repository and can keep SQL active.

## Decision

Use the following cost-reduction bundle for the prototype:

| Choice | Prototype implementation | Trade-off |
| --- | --- | --- |
| Scale web and API workloads to zero | Cold mode sets minimum replicas to zero | Cold start and first-request delay |
| Reduce Container Apps environment cost | Share one Container Apps environment | Less isolation between apps and workers |
| Reduce SQL compute cost | Request the Azure SQL free offer, use serverless capacity and one logical server | Free allowance exhaustion can auto-pause or make databases unavailable |
| Reduce SQL redundancy cost | Request local backup storage redundancy | Less recovery protection than an approved production configuration |
| Reduce messaging cost | Use Basic public Service Bus; SAS authentication is disabled and managed identity is used | No Private Link and public service endpoint |
| Reduce registry cost | Use Basic public Container Registry | Public endpoint and lower service tier |
| Reduce log cost | Retain Log Analytics logs for 30 days | Limited operational and evidence history |
| Avoid optional monitoring charges | Tracing to OTLP is off by default | No export of distributed traces unless configured |
| Avoid optional alert cost | Five-minute 5xx alert and action group are optional | No guaranteed alert coverage unless separately enabled |
| Reduce Worker and Publisher cost | Configure queue-driven publisher and worker scale to zero | Scale behavior and live Azure permissions remain unvalidated |
| Limit dependency checks | Liveness and most readiness checks avoid SQL; Mortgage readiness queries its repository | Checks do not prove the full journey and Mortgage readiness can wake SQL |
| Use Document Intelligence F0 for the document-analysis prototype | Staff-triggered classification, Layout extraction for recognized types, and synthetic training/evaluation only | Analysis allowances and quotas apply; real-data accuracy, privacy, retention and production cost are not established |
| Reduce data and identity infrastructure cost | Use one Container Apps subnet and one private-endpoint subnet, public web ingress and public service endpoints where private access is unavailable or not economical | Shared network and public service boundaries |
| Reconcile capacity later | Keep replicas and sizing deliberately small | Not based on measured production load |
| Retain prototype setup on deletion | Retain the resource group and managed identities where normal deletion requires recovery later | A later environment still has setup dependencies, but resource and data cleanup remains significant |

The SQL free offer and Azure budget are explicitly not service guarantees.
A budget can alert but cannot cap Azure charges.

## Production replacements

Before real customer or bank use, replace or reassess every prototype choice
against approved availability, recovery, privacy and security objectives:

| Prototype choice | Required production assessment or replacement |
| --- | --- |
| Cold zero-minimum replicas | Size warm capacity and scaling limits from measured load, latency and availability objectives; retain scale-to-zero only where cold starts are acceptable |
| Azure SQL free allowance and AutoPause | Provision an operational SQL tier and continuous compute policy appropriate for the service; alert and govern spending and SQL capacity |
| Serverless minimum and local backup redundancy | Select zones, capacity, SQL point-in-time retention and long-term backup protection from RTO/RPO requirements |
| Basic public Service Bus | Evaluate an appropriate tier; Private Link requires Premium. Assess private DNS and disabling public access, and size queues for objectives and cost |
| Public Basic registry | Restrict registry access, use immutable digests and approved private or controlled deployment access |
| 30-day Log Analytics retention | Select logging, monitoring and evidence retention through security, privacy and operational requirements; centralize into bank SIEM |
| Optional OTLP and 5xx alert | Configure independently managed metrics, traces and synthetic journeys with owned alerts and tested escalation |
| Scale-zero Publisher and Worker | Operate independently scheduled or continuously available reconciliation, delivery and retry workers according to recovery objectives |
| Lightweight platform probes | Add readiness and degraded modes for real dependencies, deep restricted checks, synthetic customer and staff journeys and alerting |
| Shared Container Apps environment | Segregate application, data and management boundaries according to the threat model and landing-zone design |
| Public web and staff ingress | Put web origins behind an approved WAF edge and private origin; restrict workforce access with MFA, Conditional Access and managed-device policy |
| Public Service Bus, registry and Vault endpoints | Use private connectivity and controlled egress where required; verify DNS and disable public access after migration |
| Small replica limits and in-process rate limiting | Add distributed edge and application abuse controls, load-test them and define graceful degradation |
| Document Intelligence F0 and fictional classifier | Select an approved production service and network path; budget capacity and quotas; approve data processing and retention; validate and calibrate models against representative lawful data; monitor accuracy and require governed human review |
| Prototype single-region deployment | Select zones and regions, test SQL, Blob, key, queue and application recovery, and prove measured RTO/RPO |
| Per-environment retained setup | Separate production, non-production and security responsibilities, identity permissions and data lifecycles |
| Prototype delete/create lifecycle | Replace it with protected, isolated, auditable releases and verified restore and rollback procedures |

The cost bundle must not drive production architecture by itself. Financial
controls and bank-approved technical controls must be evaluated together.

## Resilience and recovery changes

In production, separately provision and monitor:

- warm app capacity and measured maximum replica limits;
- SQL backup, restore and regional recovery;
- Blob versioning or soft-delete and isolated recovery copies;
- distributed queue reconciliation, dead-letter operations and replay;
- retention and deletion for applications, audits, documents, sessions,
  notifications and logs;
- costs for logging ingestion, Private Link, WAF, Firewalls, backup storage,
  warm capacity and notification suppliers.

The roadmap also requires an automatic, independently operated reconciliation
mechanism for pending outbox events and operational maintenance rather than
maintenance running inside the scale-to-zero Mortgage API replicas.

## Consequences

### Positive

- The prototype is explicit about why several less expensive resources are used.
- Engineers and operators can distinguish idle-cost measures from controls.
- The production migration has a concrete resource and operational checklist.
- Cost decisions do not hide the availability and security trade-offs.

### Negative

- Cold mode and free SQL offer can make the prototype unavailable or slow.
- Basic public Service Bus and registry do not meet production isolation goals.
- 30-day logs and local backup redundancy may be insufficient for assurance.
- Warm, private, zonal and central monitoring designs add significant recurring
  cost and require approval and operations.

## Alternatives considered

### Warm mode for every prototype workload

Rejected because it raises idle compute cost without being needed for
occasional demonstrations.

### Production-tier resources from the start

Rejected for the prototype because the fictional workload does not justify
the approved bank security and availability spending. It is not a substitute
for producing a production cost model before go-live.

### One feature toggle for all cost choices

Rejected. Cold/warm deployment is an implementation parameter, while SQL,
messaging, registry, network, retention and alert choices are separate Azure
resources or policies that require independent production assessment.

## Verification and remaining work

The repository does not claim that the cost bundle has been validated in Azure
for:

- whole-environment pause or resume;
- scale-to-zero Publisher and Worker behavior;
- SQL free-allowance exhaustion and recovery;
- warm-to-cold switching during active use;
- Service Bus or Resend recovery;
- guaranteed monthly Azure expenditure;
- production availability or regional failover.

These points and the production controls are described in
[the production readiness roadmap](../production-readiness-roadmap.md#productionising-the-prototype-cost-safeguards).
