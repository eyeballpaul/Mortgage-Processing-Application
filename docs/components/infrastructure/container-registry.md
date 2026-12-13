# Container Registry

## Purpose

Azure Container Registry stores application container images.

## Prototype

- Basic SKU
- Public endpoint
- Admin credentials disabled
- Push identity for deployment
- Pull identity for Container App image pulls
- Pull identity has `lifecycle: None` for app containers

## Deployment

Release tooling prefers an immutable image digest.
It falls back to a named tag if no digest is supplied.
Only changed images are rebuilt in the manual deployment workflow.

## Authentication

- CI/deployment principal receives AcrPush
- Pull identity receives AcrPull
- Runtime app identities do not need registry credentials

## Observability and operation

There is no configured registry-specific alert. On a failed deployment, inspect
the image build, digest manifest, registry permissions and app revision pull
errors. Do not substitute `latest` for a known digest during recovery. Follow
the [release procedure](../../AZURE_PROTOTYPE_GUIDE.md#release-changes-to-an-existing-prototype)
and verify database compatibility before using an older image.

Production needs image-build and pull failure alerts, provenance verification,
vulnerability response, retention and recovery testing. Registry deletion
removes stored images; preserving the database does not preserve those images.

## Cost

- Basic registry
- Storage for tags and layers
- Image build and network egress
- Retention and cleanup

## Production replacement

- Private registry access
- Approved image signing and SBOM/provenance
- Immutable digest deployment
- Vulnerability and malware scanning
- Retention, quarantine and cleanup policy
- Controlled separation between build and deploy identities

