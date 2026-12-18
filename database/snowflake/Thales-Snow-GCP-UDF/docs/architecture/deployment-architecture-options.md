# One data-protection goal. Three deployment patterns.

Choose where to run the Java adapter and CRDP backend. Compare the sidecar, Snowpark Container Services, and shared-backend patterns; open each detail page for its diagram.

**The same objective, with different deployment contracts.** All three patterns connect SQL to Thales CRDP. Cloud Run uses an external function and GCP gateway; SPCS uses a native service function. Port settings, endpoint paths, identity handling, and transport options belong to each implementation and should not be copied unchanged between them.

## Cloud Run with a CRDP sidecar

Snowflake → API Gateway → Java :8181 ⇄ localhost ⇄ CRDP :8090

Java and CRDP share each Cloud Run instance. Google manages runtime infrastructure, while your team operates the GCP project configuration. Scaling adds another container pair.

- GCP IAM, VPC integration, Secret Manager, and Cloud Logging.
- Independent cloud API lifecycle and access for authorized clients.
- Cross-platform authentication, networking, and data transfer to plan.

[Explore the Cloud Run diagram →](cloud-run-sidecar-architecture.md)

## Snowpark Container Services

SQL → native service function → Spring Boot :8083 ⇄ internal DNS ⇄ CRDP :8090

The adapter and CRDP run as separate Snowflake services. Snowflake places service instances in compute pools. Size and scale the two services independently.

- Snowflake roles, private endpoints, secrets, and platform tooling.
- Native service-function invocation from SQL.
- Compute-pool capacity, backend access, and transport to configure.

[Explore the SPCS diagram →](snowpark-container-services-architecture.md)

## Shared CRDP service

Snowflake → Java adapters A…N → shared endpoint → CRDP replicas 1…M

Separate CRDP from the Java Cloud Run instance. Multiple adapters can share a smaller backend pool, with capacity, availability, and licensing planned independently. The backend may be VM-hosted, a separate Cloud Run service, or another approved platform; it can still be containerized.

**Tradeoff:** no automatic one-to-one duplication, but additional network/authentication work and a shared capacity/failure boundary. The current HTTP client needs changes for authenticated HTTPS Cloud Run invocation.

[Explore the shared CRDP diagram →](shared-crdp-architecture.md)

## Cloud Run sidecar or Snowpark Container Services?

Both can host a Java adapter and CRDP containers. In this design, Snowflake uses an **external function through API Gateway**; an SPCS design can use a **Snowflake service function**. The application workflow can be similar, but deployment, authentication, and operations differ.

**More control over the cloud environment—not direct Kubernetes administration.** Cloud Run lets an organization operate this service in its own GCP project and apply its cloud identity, network, release, and observability practices. SPCS exposes its own container and compute-pool controls. Neither provides customer access to the underlying Kubernetes control plane, node administration, custom schedulers, or arbitrary cluster settings. Use GKE if those cluster-level controls are required.

| Consideration | Cloud Run + CRDP sidecar | Snowpark Container Services |
| --- | --- | --- |
| Operational ownership | Cloud team owns the GCP project configuration, IAM, networking, secrets, logs, and deployment pipeline. | Containers are operated through Snowflake services, compute pools, roles, and platform tooling. |
| Compute controls | Per-container CPU/memory, request concurrency, instance scaling limits, and probes within Cloud Run constraints. | Compute-pool instance families and capacity, per-container resource requests/limits, probes, and service scaling. |
| Snowflake integration | This implementation needs API Gateway, an API integration, JWT/IAM setup, and an external function. | A service function invokes an SPCS service through Snowflake’s native integration; that SQL path does not need this external GCP gateway. |
| Data path & latency | Function argument values leave Snowflake for your GCP service. Network distance and gateway overhead can affect latency and transfer cost. | Processing is inside the Snowflake-managed container environment. This may favor data locality; benchmark rather than assume faster execution. External Manager calls still need connectivity. |
| Consumers & reuse | Can serve Snowflake and other authorized clients using a shared cloud API. Those clients need the supported payload and identity contract. | Fits Snowflake-centric workloads. SPCS can also expose endpoints to external clients; API reuse is possible in both models. |
| Billing & idle behavior | GCP runtime plus gateway, registry, secrets, logging, and possible networking/transfer costs. The documented always-on sidecar configuration incurs idle charges. | Compute-pool usage plus applicable storage and transfer charges under Snowflake billing. Pool sizing, suspension, and service activity affect idle cost. |

### Cloud Run is attractive when…

- Your platform team already operates IAM, networks, monitoring, and CI/CD in GCP.
- You want an independently deployed protection API usable beyond Snowflake.
- Organizational policy prefers application runtime ownership in your cloud project.

### SPCS is attractive when…

- Snowflake is the main consumer and your team prefers native service functions and role-based operations.
- Keeping data processing in the Snowflake-managed environment is a priority.
- You want fewer cross-platform authentication and deployment components in the SQL request path.

**Tradeoffs to validate:** Cloud Run introduces cross-platform IAM and networking, plus transfer and cold-start considerations. SPCS couples this deployment to Snowflake’s available regions, instance families, and service model. Both require CRDP registration planning and correct access policies. Neither is inherently faster, cheaper, or more secure; compare representative batch workloads, data-handling requirements, and the full operating cost. These selection points are architectural assessments, not measured results.

References: [SPCS overview and service functions](https://docs.snowflake.com/en/developer-guide/snowpark-container-services/overview) · [SPCS resource/probe settings](https://docs.snowflake.com/en/developer-guide/snowpark-container-services/specification-reference) · [Compute pools](https://docs.snowflake.com/en/developer-guide/snowpark-container-services/working-with-compute-pool) · [SPCS costs](https://docs.snowflake.com/en/developer-guide/snowpark-container-services/accounts-orgs-usage-views) · [Cloud Run billing](https://docs.cloud.google.com/run/docs/configuring/billing-settings) · [Cloud Run VPC networking](https://docs.cloud.google.com/run/docs/configuring/vpc-direct-vpc)

## SQL configuration flexibility: external functions versus service functions

**SPCS service functions support `CONTEXT_HEADERS`, including `CURRENT_USER`,
but their DDL does not provide the arbitrary static `HEADERS` clause available
to regular Snowflake external functions.** This affects configuration portability,
not just the hosting or container packaging.

With external functions, the function owner can define settings such as `mode`,
`protection-profile`, `keymetadatalocation`, and `BATCHSIZE` in each function’s
HEADERS list. These are definition-time constants, not per-row values. Snowflake
forwards them as `sf-custom-*` HTTP headers to the adapter.

For SPCS, equivalent customization needs another mechanism: operation-specific
routes, service environment settings, additional SQL arguments, or server-side
named configuration profiles. The existing Spring Boot example uses explicit
routes and policy defaults. Environment settings apply to the service, while
arguments can vary per call/row. Named profiles would require implementation.

**Deployment implication:** a portable container does not make the SQL contracts
identical. The GCP handler’s header-driven mode/policy selection needs adaptation
for SPCS; shared CRDP processing can still be reused. Include
`CONTEXT_HEADERS = (CURRENT_USER)` for reveal in either model and validate the
selected identity-handling behavior.

References: [SPCS service-function syntax](https://docs.snowflake.com/en/sql-reference/sql/create-function-spcs)
and [external-function headers](https://docs.snowflake.com/en/sql-reference/sql/create-external-function).

## Implementation differences worth preserving

| Detail | Cloud Run example | SPCS example |
| --- | --- | --- |
| Java runtime | Functions Framework invoker / Jetty | Spring Boot REST controller |
| CRDP location | Sidecar in each Java instance | Separate backend service |
| CRDP address | `localhost:8090` | `CRDP_HOST:8090` over internal DNS |
| Reveal identity | CURRENT_USER required, trimmed and lowercased | CURRENT_USER trimmed/lowercased; current code also has DEFAULTREVEALUSER fallback |
| Documented adapter transport | Local HTTP to CRDP | HTTP, server TLS, or mutual TLS |

The SPCS page reflects the current neighboring project’s deployment guide and source. These are two example implementations, not a claim that their code paths or failure behavior are identical.

Prepared 22 November 2026 · Architecture selection guide. Linked detail pages and SVG diagrams are stored beside this file. For offline sharing, copy all four architecture Markdown files and their SVG diagrams.
