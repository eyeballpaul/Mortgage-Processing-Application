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

