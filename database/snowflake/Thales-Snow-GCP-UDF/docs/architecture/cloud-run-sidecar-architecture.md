# Thales CRDP beside your Java handler. Cloud Run manages the runtime.

One Cloud Run service. Two cooperating containers per instance. A deployment alternative to Snowpark Container Services, with the data-protection runtime operated in your Google Cloud project.

**A managed runtime for your data-protection service.** Deploy the Java adapter and CRDP sidecar together; Cloud Run provisions instances, routes requests, monitors startup, and scales the container pair. Your team configures resources, concurrency, identity, and network integration while Google operates the underlying infrastructure. This provides a **GCP-hosted alternative to Snowpark Container Services (SPCS)** for connecting Snowflake to Thales CRDP. [How Cloud Run works ↗](https://docs.cloud.google.com/run/docs/overview/what-is-cloud-run)

## Snowflake → authenticated Java ingress → local CRDP sidecar

CRDP 1.3.1 configuration documented in this repository · logical architecture

![Architecture diagram](images/cloud-run-sidecar-architecture.svg)

## Scaling & cost: one Java container + one CRDP sidecar per instance

**The containers scale together.** Every additional Cloud Run instance starts another Java container and another CRDP container. Each Java adapter calls its own `localhost:8090` sidecar. You can set different CPU and memory allocations for the two containers, but you cannot independently scale their counts within this service.

### First option: serve more requests per pair

One Java container can handle multiple concurrent requests that share its CRDP sidecar. The documented starting configuration uses concurrency **1**. Testing higher concurrency and suitable batch sizes may reduce the number of pairs needed; measure Java and CRDP capacity, memory, latency, and error rates before increasing it.

### For independent scaling: separate the backend

Deploy CRDP as a separate backend with its own capacity controls. Multiple Java instances can then use a shared endpoint backed by fewer CRDP instances. This adds network and authentication configuration; an authenticated HTTPS Cloud Run backend also requires changes to the current Java HTTP client. A VM-hosted CRDP backend is another option.

**Cost planning:** the sidecar design duplicates CRDP capacity as Java scales. The documented minimum-one, instance-based billing configuration incurs idle charges. Confirm Thales licensing for running instances, replacements, and deployment overlap; Cloud Run instance settings should not be treated as a strict license counter. The SPCS example already uses separate Java and CRDP services.

See [Cloud Run multi-container behavior](https://docs.cloud.google.com/run/docs/deploying#deploying_multiple_containers_to_a_service), [request concurrency](https://docs.cloud.google.com/run/docs/about-concurrency), and [billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings). This note describes design choices; it does not change the deployed configuration.

## What happens behind the endpoint?

### The SQL function calls a persistent Java HTTP service.

Snowflake sends rows, settings, and user context through API Gateway. The gateway authenticates to Cloud Run using its backend service account. The Java invoker keeps a JVM and HTTP server running for the instance lifetime, loads `function.jar`, and maps each request to the handler. Java calls the CRDP API over `localhost:8090`; the response travels back through Java and the gateway. A new JVM is not launched for every SQL row.

### You define the service; Google manages its execution.

A revision captures your container images and runtime configuration. Cloud Run starts instances with both Java and CRDP, shares their local network, and manages their lifecycle. Your team controls the exposed service settings and deployment process within GCP. Sidecars and declarative YAML provide familiar Kubernetes-style concepts, with a service-level operating model. [Multi-container deployment ↗](https://docs.cloud.google.com/run/docs/deploying#deploying_multiple_containers_to_a_service)

### Scaling adds another Java + CRDP pair.

The startup dependency waits for CRDP’s `/healthz` on 8080 before Java starts on 8181. When Cloud Run adds instances, each gets its own CRDP sidecar; CRDP is not one shared backend for all instances. The documented starting configuration uses a minimum of one instance, a maximum of two, concurrency one, and instance-based billing for background CPU. These are example settings, not a live inventory. Idle capacity incurs charges; replacements can re-register CRDP clients, so token reuse and ephemeral state must be planned.

## Three ports. Three distinct responsibilities.

| Listener | Port | Purpose |
| --- | --- | --- |
| Java ingress | `8181` | Cloud Run routes authenticated service traffic to Java. |
| CRDP API | `8090` | Java calls protectbulk / revealbulk over localhost. |
| CRDP health | `8080` | Cloud Run checks `/healthz` for this CRDP version. |

Java uses 8181 because CRDP’s health listener already occupies 8080. Only Java is the configured ingress container; CRDP has no separate public service endpoint in this design.

## Control where your platform team works

**Runtime configuration:** set CPU and memory per container, concurrency, instance limits, startup checks, and container dependencies within Cloud Run’s supported limits.

**GCP operations:** use your project’s IAM, Secret Manager, Cloud Logging, image registry, deployment pipelines, and supported VPC networking options.

**Independent releases:** update the protection service through the cloud team’s processes while preserving the Snowflake SQL interface.

SPCS also supports resource settings, probes, service scaling, and compute-pool configuration. The key choice is the operating environment and integration model, not simply “more container settings.”

## Application settings and identity

```sql
HEADERS = (
'CRDPIP' = 'localhost',
'CRDPPORT' = '8090',
'mode' = 'revealbulk',
'protection-profile' = 'char-external',
'keymetadata' = 'YOUR_EXTERNAL_VERSION'
)
CONTEXT_HEADERS = (CURRENT_USER)
```

Illustrative SQL fragment, not a full function definition. Java reads settings from `sf-custom-*` headers with environment fallbacks, and normalizes the reveal user to lowercase. CRDP evaluates its access policy. A direct Cloud Run test also requires an IAM identity token and invocation permission; a user-context header is not an authentication token.

## What this diagram intentionally reflects

- The adapter uses Google’s Java invoker / Jetty, rather than a Spring Boot controller.
- The active CRDP path calls bulk REST endpoints, even for a one-row request.
- CipherTrust Manager supplies registration, keys, and policy configuration over HTTPS. The local sidecar performs the shown protect/reveal operations.
- CADP SDK examples are a separate path in this repository; they are not an extra dependency in this CRDP request chain.

DOCUMENTED TOPOLOGY · NOT LIVE CLOUD STATE

[Repository: CRDP sidecar deployment](../deployment/deploy-crdp-sidecar.md)[Repository: separately hosted CRDP](../deployment/deploy-snowflake-udffunctions-gcp.md)[Google: Cloud Run overview](https://docs.cloud.google.com/run/docs/overview/what-is-cloud-run)[Google: multi-container deployment](https://docs.cloud.google.com/run/docs/deploying#deploying_multiple_containers_to_a_service)[Google: runtime contract](https://docs.cloud.google.com/run/docs/container-contract)

Prepared 22 November 2026 · Based on this repository’s CRDP 1.3.1 sidecar configuration. Ports and resource settings are deployment-specific. Illustrative architecture, not a vendor certification statement.

Cloud Run manages infrastructure and lifecycle; application correctness, CRDP registration policy, access configuration, and data handling remain part of the solution design. See repository documentation for the example’s current limitations.
