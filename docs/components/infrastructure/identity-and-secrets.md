# Managed Identity and Secrets

## Purpose

This page covers workload identities, Entra application identities and the
prototype's limited secret storage.

## Prototype identities

| Identity | Primary access |
| --- | --- |
| Mortgage API | Mortgage SQL and documents |
| Products API | Products SQL |
| Customer Web | Customer sessions and Data Protection key container |
| Staff Web | Staff Data Protection key container |
| Outbox Publisher | Mortgages outbox and notification queues |
| Notifications Worker | Notification SQL and receive queue |
| Notifications Scaler | Service Bus namespace metrics |
| Bootstrap | SQL administration and migrations |
| Pull | Container Registry image pull |

## Authentication boundaries

- Staff users authenticate with Entra OpenID Connect
- Customer workload authenticates to API with managed identity
- Staff delegated token is used by staff Web to call Mortgage API
- SQL and Blob use managed identity
- Service Bus use managed identity
- Products and Eligibility use distinct API keys in the prototype

## Secret storage

Staff and customer Entra configuration may use local User Secrets or Azure
secure configuration.

Optional Resend:

- API key in Key Vault
- Container App secret reference
- Demo inbox recipient
- Public Key Vault endpoint in prototype
- Managed identity secret reference

## Rotation

Products API and Eligibility API keys require coordinated service maintenance;
overlapping keys are not currently supported.

Resend, staff and app credentials require bank-approved owners, rotation and
recovery procedures in production.

## Cost

- Managed identities have low direct cost
- Key Vault transactions and private endpoints
- Resend charges
- Secret operations and audit storage

## Production replacement

- Separate environments and identities
- Just-in-time and privileged access
- Resource- and queue-scoped roles
- Private vault connectivity
- Customer-managed keys/HSM when required
- Secret rotation and emergency break-glass
- Access reviews and separation of duties
