# Productionisation roadmap for a UK bank

This is a gap-analysis checklist for evolving the demonstration into a
production mortgage service. It is not a claim of regulatory compliance, a
security certification, or legal advice. The bank's product owners, security,
privacy, compliance, architecture, resilience and operations teams must decide
which controls apply, set their required outcomes, and approve the design.
Requirements vary with the firm's permissions, business model, customer
journey, data and operating arrangements.

## What this prototype is (and is not)

The application uses fictional products and indicative eligibility rules. It
does not contact a credit bureau, make a real lending decision, or
connect to a lender's systems. Do not enter real customer information or use it
to originate, assess or service a real mortgage.
The optional Resend integration sends only generic demo email to an
operator-configured inbox; it is not a customer notification service.

The Azure deployment is a development/interview prototype, not a production
security boundary. In particular:

- Customer and staff web apps have public ingress, while APIs use internal
  app-level ingress in the same Container Apps environment. This keeps APIs off
  the public internet but does not provide a separate environment or subnet
  boundary between web apps, APIs and workers. Staff access is not restricted
  to a bank network or managed device.
- SQL and Blob Storage use private endpoints, but the Service Bus Basic
  namespace and container registry are public endpoints. Basic Service Bus
  does not support Private Link.
- Web request limiting is in-process and per replica. It is not a distributed
  control or a reliable client-identity boundary behind a proxy. Shared
  replica-wide limits can also reject legitimate visitors.
- Staff token caching is in memory. The event-driven publisher, separate
  notification worker and their scale-to-zero behavior still need live Azure
  validation.
- Resend delivery, Key Vault integration and the email recovery procedure need
  live validation. Provider acceptance does not prove inbox delivery, and an
  ambiguous result can lead to duplicates.
- Audit entries are stored with application data; that alone does not provide
  a tamper-evident, centrally monitored security audit service.
- The optional staff document-analysis prototype sends selected document
  content to Azure Document Intelligence. It uses fictional classifier samples
  and has no real-document accuracy validation, approved data-processing or
  retention assessment, dedicated quota/cost alert, or production model
  governance. Do not send real customer documents.
- The deployment is single-region and does not provide a complete, tested
  recovery solution for every database, document, key and dependent service.
- There is no production support model, 24/7 monitoring, incident response
  process, independently approved release process or demonstrated service
  capacity.

These are examples of work to resolve, not an exhaustive risk assessment.

## Productionising the prototype cost safeguards

The limited probes, zero minimum replicas, free SQL allowance and
event-driven publisher are deliberate measures to reduce the cost of an
occasionally used demonstration. They can add cold-start delays, leave a
database unavailable after its free allowance is exhausted, and leave an
outbox event pending after a lost wake-up. They are not a production service
level or a guarantee of savings. Before using these designs for a real service:

Mortgage API readiness queries its repository, including SQL when SQL-backed;
warm-mode probes can therefore keep SQL active. The web readiness checks alone
do not establish full journey health.

- **Health and monitoring:** Keep liveness independent of downstream services
  so a database outage does not cause a restart storm. Design readiness and
  degraded modes around each app's actual ability to serve traffic, avoiding
  cascading failures. Add controlled dependency checks, independent synthetic
  customer and staff journeys, and alerts for dependency failure, latency,
  replica availability and SQL exhaustion. Restrict deep-check access and
  response detail, and select frequency and timeouts deliberately; the
  prototype's operator-key and per-replica rate limits are not a production
  monitoring or access-control strategy.
- **Capacity and availability:** Set minimum and maximum replicas, warm
  capacity, scaling rules, zones and database capacity from agreed availability
  and latency objectives and measured load. Retain scale-to-zero only where
  cold starts and failure recovery meet those objectives. Provision a SQL
  tier and spending policy suitable for continuous operation rather than
  relying on the prototype's free-limit exhaustion setting. Test SQL resume,
  connection pooling, traffic spikes and regional failure.
- **Outbox delivery:** Keep the transactional SQL outbox, but add an automatic,
  independently operated reconciliation mechanism, such as a scheduled drain
  or a suitably designed change-data-capture publisher, so lost wake-ups and
  expired leases cannot leave events pending indefinitely. Set delivery
  objectives and alert on oldest unpublished event, retries and dead letters;
  provide controlled replay and test SQL/queue outages and crashes. Preserve
  idempotent consumers and duplicate handling: SQL and a Service Bus send
  are not one atomic transaction. A schedule or continuously available
  processor also has a cost and must meet the chosen recovery objective.
- **Background maintenance:** The prototype runs draft maintenance inside
  Mortgage API replicas, so it may query SQL while replicas run and will not
  run when they are all at zero. Move time-critical expiry and cleanup to an
  independently scheduled, monitored and idempotent process with suitable
  retry and concurrency controls. Test it during application and database
  outages.
- **Customer experience and data safety:** Retain clear temporary-unavailable
  responses and submission status recovery, but define retry, timeout,
  accessibility and support behavior for each failure mode. Protect against
  duplicate submissions when an outcome is uncertain. Review customer session
  durability and the cost of buffering responses before committing session
  changes, including concurrent document downloads; load-test with real
  deployment settings. Replace the staff in-memory token cache with an
  appropriate shared, protected cache if the availability design requires it.
- **Cost governance:** Forecast and monitor the cost of warm capacity,
  database compute, queues, networking, logging, backups and recovery.
  Configure accountable alerts and operational responses; budgets alone do
  not stop charges. Production changes need separate security, privacy,
  resilience and operational approval, not just a larger budget.
- **Document analysis:** Before processing real documents, obtain privacy,
  legal, security and supplier approval for data location, purpose, retention,
  deletion and access. Validate and calibrate models against representative
  lawful data, define governed human review and correction, test unknown and
  poor-quality documents, and establish quality, quota, cost and failure
  monitoring. Select a production tier and network path against approved
  requirements; the prototype F0 classifier and synthetic holdouts are not
  evidence of accuracy.

Validate these choices end to end in a production-like environment; the current
Azure scale-from-zero, wake-up delivery and recovery behavior remains unverified.

## Roadmap

### 1. Agree the business, customer and regulatory outcomes

- Identify the important business services this system would support, their
  customers and dependencies. Define availability and recovery objectives,
  customer impact tolerances, peak demand and acceptable degraded modes.
- Map the end-to-end customer and staff journeys, including application
  submission, document handling, customer support, assessment, decision,
  withdrawal, correction, complaints and failure recovery.
- Have the bank's compliance and legal teams determine which FCA/PRA rules,
  conduct requirements, records obligations and notifications apply. For a UK
  mortgage journey, assess the relevance of the FCA's
  [Consumer Duty](https://handbook.fca.org.uk/handbook/prin2a/) and
  [MCOB responsible-lending requirements](https://handbook.fca.org.uk/handbook/mcob11/).
  Applicability depends on the firm's role and the product; a technical
  implementation cannot establish compliance.
- Assess operational-resilience obligations and scenarios with the bank's
  resilience owners. Where applicable, use FCA
  [SYSC 15A](https://handbook.fca.org.uk/handbook/sysc15a/) to guide important
  business service mapping, impact tolerances and severe-but-plausible scenario
  testing.
- Classify personal, financial, identity and document data. Define the lawful
  purpose, minimisation, access, retention, deletion, subject-rights and
  disclosure requirements. Complete a DPIA when required; consult the bank's
  DPO and the ICO's [DPIA guidance](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/accountability-and-governance/guide-to-accountability-and-governance/data-protection-impact-assessments/).
- Assess Azure and every other material supplier as part of third-party risk
  management: data location, subcontractors, resilience, incident notice,
  audit/evidence, concentration risk, contractual controls and an achievable
  exit or continuity plan. PRA-regulated firms should have their compliance
  and procurement teams assess the current
  [PRA SS2/21 expectations](https://www.bankofengland.co.uk/prudential-regulation/publication/2021/march/outsourcing-and-third-party-risk-management-ss).

**Deliverables:** approved requirements and data classification, threat model,
privacy assessment, service/dependency map, supplier assessment, and an
architecture decision record with accountable owners.

### 2. Establish the bank's cloud and identity foundations

- Deploy into the bank's Azure landing zone and governance model, not an
  individual prototype subscription. Separate production, non-production and
  security/management responsibilities; use policy, resource locks where
  appropriate, approved regions, tagging, cost controls and configuration
  monitoring.
- Use a bank-approved network design with segmented subnets, controlled
  ingress and egress, private DNS, firewall policy and monitored routes.
  Expose customer traffic through an approved edge with WAF, bot/abuse
  protection and DDoS controls; prevent direct access to origins that bypasses
  those controls.
- Assess Azure Front Door Premium with managed WAF rules and Private Link to a
  workload-profile Container Apps environment with public network access
  disabled. Configure private endpoints, DNS, approved origins and certificates;
  verify the default origin hostname cannot bypass the edge. Tune managed rules,
  bot controls, request-body inspection limits and distributed rate limits,
  test false positives and upload handling, and monitor blocked traffic. Front
  Door Standard only supports custom WAF rules and does not provide Private
  Link origins. Azure Firewall or an approved equivalent controls network
  egress; it is not a substitute for an HTTP WAF.
- Restrict staff access according to the bank's operating model: workforce
  identity, phishing-resistant MFA where required, Conditional Access,
  managed-device and risk policies, privileged access controls, and an
  approved private access path if the service is staff-only. Public reachability
  must not be mistaken for public authorization.
- Select an approved customer identity and account-recovery model if customers
  need persistent accounts or sensitive self-service. Design account recovery,
  step-up verification and support-agent access against account-takeover and
  social-engineering threats.
- Keep workload identities separate by app, environment and task. Remove
  unnecessary broad roles; use resource/queue-scoped least privilege, just-in-
  time privileged access, access reviews and separation of duties. Monitor
  emergency access and privileged role changes.
- Keep secrets out of source, images, pipelines and logs. Prefer managed
  identities and federated workload identity; store unavoidable secrets and
  encryption keys in the bank-approved vault/HSM service with rotation,
  ownership and recovery procedures.

**Deliverables:** approved landing-zone deployment, network and identity
design, access matrix, privileged-access process and tested environment
separation. The [proposed production diagram](architecture.md#proposed-production-deployment)
contrasts with the current prototype; neither diagram is proof of live controls.

### 3. Harden application and data handling

- Put public web origins behind the approved edge; add centrally managed
  security headers, TLS policy, request-size limits, bot controls and
  distributed rate limiting. Review session lifetime, cookie settings,
  anti-forgery controls, enumeration, abuse cases and customer-support
  workflows.
- Use private connectivity for all supported data and messaging services.
  For Service Bus Private Link, evaluate Premium capacity and cost, configure
  private DNS and disable public network access after validating private
  connectivity. Restrict registry access and deployments as well. A private
  endpoint is one layer, not a replacement for identity authorization.
- Apply bank-approved encryption at rest and in transit, key ownership,
  rotation, separation and recovery. Determine whether customer-managed keys
  or HSM-backed keys are required. Encrypt and protect backups as well as
  primary data.
- Create a data lifecycle for applications, audit history, documents,
  notifications, caches and temporary files. Set retention and deletion from
  legal and business requirements rather than choosing an arbitrary duration.
  Define legal holds, correction, export and secure disposal.
- Add durable document safety controls: extension and content validation,
  malware scanning/quarantine, size limits, access logging, recovery and
  reconciliation of uploads whose database outcome is uncertain.
- Keep the current role and ownership checks as a foundation, then review
  authorization for every endpoint and object. Add controlled support access,
  strong staff session handling, break-glass procedures and auditable
  maker-checker approval for sensitive operational actions.
- If real affordability or eligibility assessment is introduced, replace the
  demonstration rules only under the bank's lending, model-risk, conduct and
  data-governance processes. Establish validated inputs, policy/rule versions,
  decision evidence, explainability, human review and correction/escalation
  paths; do not treat a sample calculation as a lending decision.

**Deliverables:** reviewed abuse cases and authorization matrix, data-flow
controls, verified private service paths, retention schedule and approved
decisioning/integration design.

### 4. Engineer resilience and recoverability

- Define RTO/RPO for each important business service and data store. Design
  zone resilience and regional recovery to meet those objectives; select the
  region pair and data-residency approach with the bank.
- Configure and verify backups for SQL, documents, keys and configuration.
  Set appropriate SQL point-in-time and long-term retention, Blob versioning
  or soft-delete/immutability protections, and isolated backup access. Ensure
  ransomware or production-admin compromise cannot trivially delete every
  recovery copy.
- Run restore and failover exercises regularly. Verify data correctness,
  access, keys, DNS, queues and application behavior after recovery, and record
  measured recovery times. A backup setting or restore command is not proof of
  recoverability.
- Make the submission/outbox/queue/worker path operationally complete:
  idempotent handlers, bounded retries, poison-message handling, alerting,
  controlled dead-letter inspection and replay, retention, duplicate
  protection, and tested recovery from partial failures. Prove behavior under
  queue outages, database outages and worker restarts.
- Load- and soak-test the full customer and staff journeys, including peak
  application periods, document sizes, database contention and downstream
  timeouts. Set capacity, scaling limits, quotas and graceful-degradation
  behavior from measured results.

**Deliverables:** approved continuity and recovery plans, tested backups and
failover, operational queue runbooks, and performance evidence against agreed
targets.

### External email provider assessment

The optional prototype Resend path is not a production customer notification
service. Before adopting it:

- Perform supplier, privacy and contractual due diligence, including the DPA,
  subprocessors, international transfers, retention, breach notification,
  support, exit and continuity requirements. Resend states that account data,
  including email metadata, logs and API records, is stored in the United
  States even when email is sent from Ireland. See its
  [region documentation](https://resend.com/docs/dashboard/domains/regions)
  and [privacy information](https://resend.com/security/gdpr). Assess this
  against the bank's UK data-protection and data-residency requirements; select
  another provider if it cannot meet them.
- Design an authorised, immutable submission-time recipient snapshot, minimal
  message content, retention and deletion. The current worker only sends to
  one configured demo inbox and does not resolve a customer recipient.
- Protect provider credentials in an approved vault with least-privilege
  identities, separate environments, access monitoring, rotation and recovery.
  Protect app deployment and secret-list permissions as well as direct vault
  access. Use approved private vault connectivity and controlled egress where
  required; the prototype vault and outbound provider connection are public.
- Engineer durable scheduled retries, queue-age and dead-letter alerts,
  reconciliation, and a tested recovery process. A Resend acceptance ID is not
  proof of delivery. Use authenticated, replay-protected delivery/bounce
  webhooks if needed; secure and monitor the new inbound endpoint. Handle
  uncertain outcomes, provider idempotency expiry, duplicate delivery,
  suppression and provider outages explicitly.
- Verify the sender domain, SPF, DKIM and DMARC, monitor deliverability, and
  define customer support and an alternative provider or manual process if
  required by the service objectives.
- Forecast Resend subscription, overages, transactional volume, Azure worker,
  SQL, vault, egress, alerting and support costs. Set accountable usage limits
  and alerts across both vendors; an Azure budget does not cap Resend charges.

The prototype records attempts and a payload fingerprint in SQL, does not
automatically prune them, and requires operator intervention for dead letters.
Replace these demo policies with approved data and operational lifecycles.

### 5. Operate it as a financial service

- Centralize security, identity, network, application, database and platform
  events in bank-approved monitoring/SIEM. Make privileged and sensitive
  business actions attributable and tamper-evident; restrict log access and
  retention, and avoid logging credentials, tokens or unnecessary customer
  data.
- Create actionable alerts for service health, anomalous access, authorization
  failures, data exfiltration indicators, queue age/dead letters, backup
  failures, capacity and security-control drift. Test alert delivery and
  escalation; do not depend on a single application log pipeline.
- Integrate vulnerability management, cloud security posture monitoring,
  endpoint/runtime protection and incident response with the bank's security
  operations centre. Define incident classification, evidence preservation,
  customer/regulator communications and supplier escalation with the relevant
  control owners.
- Provide named service ownership, on-call coverage, runbooks, support
  procedures, change windows, maintenance plans, service objectives and
  customer communications for planned and unplanned disruption.
- Review cloud-provider and other supplier continuity, incident and exit plans
  with the bank. Include dependency failures and loss of a region/provider in
  resilience exercises.

**Deliverables:** monitored service with tested runbooks, incident and
continuity procedures, service ownership and control evidence.

### 6. Make delivery and assurance suitable for production

- Separate deployment identities and permissions by environment. Require
  protected branches, peer review, change approval, production environment
  approval and separation between building and deploying. Keep federated
  credentials narrowly scoped and regularly reviewed.
- Add automated secret, dependency, license, source, container, IaC and
  configuration scanning. Produce and retain an SBOM and build provenance;
  pin and verify dependencies and base images, scan artifacts, and deploy
  immutable, approved image digests from a controlled registry.
- Test security and behavior in CI and pre-production: unit and integration
  tests, authorization tests, migration compatibility, DAST, penetration
  testing, load tests and recovery/failure scenarios. Track findings through
  risk-based remediation and formal exceptions.
- Use staged rollout, health gates and a tested rollback strategy. Apply
  expand-and-contract database changes, preserve backward compatibility
  during rollout, and rehearse rollback without losing submitted applications
  or audit evidence.
- Continuously assess configuration drift and policy compliance. Record
  release evidence, approvals, test results, migration outcomes and any
  accepted residual risk.

**Deliverables:** approved secure SDLC, controlled release pipeline, verified
artifact chain, security test evidence and production change records.

## Production go-live gate

Do not treat a successful build or deployment as approval to handle real
customer data. Before go-live, require explicit sign-off from the accountable
business owner and the bank's architecture, security, privacy, compliance,
resilience, data and operations owners. Confirm that:

- the applicable obligations, customer outcomes, risks and residual-risk
  owners are documented;
- the threat model and security assessment have no unresolved blocker;
- staff and customer access paths, least privilege and incident monitoring
  have been tested;
- data lifecycle, backup, restore, recovery and service exit have been
  exercised against approved objectives;
- load, failure, security and end-to-end business tests have passed; and
- support, on-call, customer communications, escalation and change procedures
  are staffed and rehearsed.

## Keep the useful prototype foundations

Productionisation does not automatically mean replacing the application with
microservices or Kubernetes. The existing separation between web apps, APIs,
data ownership and the notification worker, along with managed identities,
private SQL/Blob access, transactional audit writes, optimistic concurrency and
the submission outbox, are useful design foundations. Retain or evolve them
where they satisfy the bank's measured requirements and approved platform
standards; introduce complexity only to address a demonstrated requirement.
