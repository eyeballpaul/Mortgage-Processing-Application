# Container Apps Environment

## Purpose

The prototype uses one shared Consumption Container Apps environment for web
apps, APIs, worker, publisher and database bootstrap job.

## Prototype

- Delegated subnet: `10.42.0.0/24`
- VNet: `10.42.0.0/16`
- Public web ingress load balancer
- Internal app-level API ingress
- No ingress for worker, publisher or bootstrap
- Shared environment for all workloads

The shared environment reduces quota and infrastructure cost but does not isolate
apps or network traffic as strongly as separate environments.

## Authentication

Environment workloads use separate user-assigned identities:

- mortgage API
- Products API
- customer web
- staff web
- outbox publisher
- notifications worker
- bootstrap
- pull
- scaler

## Observability

All Container App console logs feed a shared Log Analytics workspace.
OTLP export is optional.
The optional HTTP 5xx alert does not establish environment or replica
availability. No dedicated environment-availability alert is configured.
Inspect environment provisioning, app revisions, networking and workspace
ingestion when workloads fail. Production needs owned replica, environment,
DNS and connectivity alerts and independent synthetic monitoring.

## Cost

- Environment quota and management
- Replica compute
- Log ingestion
- VNet/delegation infrastructure
- Private endpoint resources outside the environment

## Production target

- Approved landing zone
- Segmented workload environments or workload profiles
- Private app origins
- Controlled ingress and egress
- Policy and configuration monitoring
- Separate security and management responsibilities

## Operation and recovery

The environment remains provisioned while individual apps scale to zero.
Changing or deleting shared infrastructure can affect every workload.
Review the [deployment plan](../../DEPLOYMENT_PROCEDURES.md), resource and data
ownership before applying changes; check individual app health and logs after
deployment. Deletion is not a pause and can permanently remove dependent
prototype data.

