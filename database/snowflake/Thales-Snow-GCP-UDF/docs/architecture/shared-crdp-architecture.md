# Scale the Java adapters. Share the CRDP service.

A third deployment option: move CRDP outside the Java adapter’s service instance and connect through a shared network endpoint. CRDP can still run in a container—the distinction is that it is independently hosted, not a dedicated sidecar.

**Many adapters can use a smaller CRDP pool.** Each Java instance calls the same logical CRDP endpoint. The backend may start with one CRDP instance or route to multiple healthy replicas. You manage Java and CRDP capacity separately; adding a Java instance no longer creates another CRDP container automatically. This is a proposed topology, not a change to your running sidecar deployment.

## Snowflake → Java adapters → shared CRDP endpoint → CipherTrust Manager

Logical topology · backend hosting, authentication and routing depend on deployment

![Architecture diagram](images/shared-crdp-architecture.svg)

## One service endpoint does not have to mean one container

### Replace the local hop with an explicitly configured backend.

The SQL interface and gateway can remain at the Java entry point. Java batches values and calls the shared CRDP API across the network. For multiple backend replicas, a managed service endpoint or load balancer distributes traffic and checks health. Each CRDP replica must be registered and have consistent policy/key access. Other applications can use the service if their authentication, policy, and API contracts permit it; a single caller’s reveal context is not automatically trusted for all consumers.

### Choose hosting to match persistence and operational requirements.

A VM can provide a stable host and persistent disk; multiple VMs need explicit routing and health management. A separate Cloud Run service can supply a managed HTTP endpoint and independent instance controls, after validating the CRDP image, ingress/probes, authentication, registration, and background CPU needs. A separately operated container platform is another option. GKE is only needed if the organization wants Kubernetes-level control, not simply because CRDP is shared.

### Decoupling gives you control, not unlimited backend capacity.

For illustration, four Java instances might use one CRDP instance; the right ratio depends on batch size, CPU, latency, and policy workload. A VM does not autoscale merely because more Java instances exist. Configure and test a backend autoscaler or provision capacity explicitly. Cloud Run backends use their own traffic/CPU/concurrency signals and limits, not the Java service’s instance count. Keep enough headroom for bursts, failover, and registration delays. [Cloud Run scaling behavior ↗](https://docs.cloud.google.com/run/docs/about-instance-autoscaling)

## Choose how to host shared CRDP

| Backend | Useful when | Plan for |
| --- | --- | --- |
| VM / VM pool | Stable hosts and persistent state matter. | Host maintenance, TLS, redundancy, load balancing, scaling. |
| Separate Cloud Run service | You want a managed HTTP backend and independent service limits. | CRDP compatibility, startup/registration, IAM, ingress/probes and idle CPU. |
| Other container platform | You already operate a CRDP platform. | Reachability, service discovery, access control and shared capacity. |

The external host could be in GCP, another cloud, or your own environment. Network latency, connectivity, data handling, and transfer charges must be assessed for that location.

## Cost and availability tradeoffs

- **Potential benefit:** avoid creating a CRDP instance for every Java instance; reuse backend capacity across workloads.
- **Additional costs:** hosting, load balancing, TLS/identity operations, monitoring, and any applicable network transfer.
- **Shared bottleneck:** cap or queue callers appropriately; one overloaded backend affects every consumer.
- **Availability:** a single CRDP instance is a single failure point. Add redundancy if required and include it in the cost model.

Confirm Thales licensing for replica count, replacements, and deployment overlap. An instance cap is not a strict license counter. Independent scaling can reduce duplication, but it does not guarantee lower total cost.

## What the current Java code already supports

The handler can address a separately reachable CRDP host using `CRDPIP` and `CRDPPORT`, with the existing header-over-environment precedence. Its current outbound URL is:

```text
http://<CRDPIP>:<CRDPPORT>/v1/protectbulk
http://<CRDPIP>:<CRDPPORT>/v1/revealbulk
```

**A remote HTTP host is not the same as an authenticated Cloud Run backend.** The current client does not implement configurable HTTPS or backend Google ID-token injection. Do not assume changing CRDPIP alone enables those features. Prefer server-controlled destinations for a shared deployment; review whether caller-defined destination overrides should remain available.

## Changes needed for a managed HTTPS backend

- Add a validated base URL / scheme setting and appropriate CA trust or mTLS support for the selected transport.
- For IAM-protected Cloud Run calls, implement an approved service-to-service identity path and grant the caller invocation permission.
- Configure backend ingress on the CRDP API, with a separate health probe if required. Public Cloud Run URLs use HTTPS without an exposed `:8090` suffix.
- Remove the Java→sidecar startup dependency; add backend timeouts, connection reuse, and clear downstream failures.

Google also documents managed authentication/routing options for eligible environments. Evaluate support before selecting a design; this example has not configured them. [Service-to-service authentication ↗](https://docs.cloud.google.com/run/docs/authenticating/service-to-service)

## A practical migration sequence

1. Provision a separate CRDP backend and verify its registration and protection policies.
2. Validate the network, TLS/identity path, and health checks from the Java runtime.
3. Prepare a Java-only Cloud Run revision, removing the CRDP sidecar and its startup dependency. Retain a working Java ingress port.
4. Point Java to the shared backend; remove or update Snowflake headers that still specify `localhost`.
5. Test protect/reveal, user context, versions, timeouts, partial failures, and representative concurrency.
6. Tune the two capacity limits independently and measure total cost. Keep the old revision available for rollback.

This is an architecture/migration outline, not deployment-ready commands. It does not change the application, IAM, service YAML, or cloud resources.

[All deployment options](deployment-architecture-options.md)[Existing separately reachable CRDP guide](../deployment/deploy-snowflake-udffunctions-gcp.md)[Dedicated sidecar architecture](cloud-run-sidecar-architecture.md)[Google: service authentication](https://docs.cloud.google.com/run/docs/authenticating/service-to-service)[Google: instance scaling](https://docs.cloud.google.com/run/docs/about-instance-autoscaling)

Prepared 17 December 2026 · Proposed shared-backend option, based on the current repository. Validate vendor support, registration/persistence requirements, and security for the chosen hosting model. Neither autoscaling nor licensing behavior is implied by the drawing.
