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
| Document Intelligence | System identity reads only the fictional classifier-training container |

## Authentication boundaries

- Staff users authenticate with Entra OpenID Connect
- Customer workload authenticates to API with managed identity
- Staff delegated token is used by staff Web to call Mortgage API
- SQL and Blob use managed identity
- Mortgage API and deployment identities use Cognitive Services User for the
  F0 Document Intelligence account
- Document Intelligence uses its system-assigned identity for training Blob
  reads; no service key or storage key is used
- Service Bus use managed identity
- Products and Eligibility use distinct API keys in the prototype

## Secret storage

Staff client credentials and service keys use local User Secrets or Azure
secure configuration; the customer workload uses managed identity in Azure.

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

## Observability and operation

There is no complete identity-failure, role-drift or secret-expiry alert.
Investigate Entra sign-in, app logs and resource authorization failures without
recording token or secret values. Verify principal, role scope and private DNS
before changing permissions. Rotate paired API keys together; follow the
[setup and permissions guide](../../azure-on-demand-setup.md) and
[staff troubleshooting](../../azure-advanced-deployment.md#staff-sign-in-troubleshooting).
Production requires named owners, access reviews, monitored expiry and tested
emergency rotation.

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
