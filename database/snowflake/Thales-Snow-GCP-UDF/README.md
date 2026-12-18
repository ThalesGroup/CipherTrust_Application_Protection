# Protecting Snowflake data with external user defined functions and Thales CRDP

This project demonstrates how to protect and reveal sensitive data in Snowflake through external functions backed by Thales CipherTrust technologies. The examples use format-preserving encryption (FPE) to retain the character format required by the selected algorithm or protection policy.

Two approaches are provided:

CipherTrust Application Data Protection (CADP): Java handlers use the CADP for Java SDK and its cryptographic provider to encrypt or decrypt values.
CipherTrust RESTful Data Protection (CRDP): a Java handler calls REST APIs to protect or reveal values using protection policies managed in CipherTrust Manager.
Google Cloud hosts the HTTP handlers connecting Snowflake to these Thales interfaces. This README introduces the code; detailed deployment instructions are linked below. These are proof-of-concept examples. Recent header, user-context, and per-row metadata enhancements apply to the CRDP bulk handler and have not been applied to all CADP examples.

This project provides the capability to connect Snowflake SQL to **CipherTrust RESTful Data Protection (CRDP)** to protect sensitive column values and reveal them according to centrally managed policies. This project provides Java adapters, sample Snowflake functions, and deployment examples for the integration.

**CRDP is the recommended approach for new implementations in this project.** CADP for Java examples remain available for direct SDK integration. The recommendation favors the policy-driven REST architecture; CADP also integrates with CipherTrust Manager.

## Why CRDP

CRDP separates the application’s protect/reveal calls from much of the cryptographic implementation and policy configuration:

- **Centralized policy management:** security teams manage protection policies, key access, and reveal behavior through CipherTrust Manager.
- **Crypto agility:** supported protection methods and key versions can evolve through policy-driven configuration, reducing cryptographic logic embedded in the adapter. Algorithm or policy changes still require compatibility, data-migration, and application testing.
- **Separation of duties:** developers integrate the API, security administrators govern policies and keys, and platform teams operate the runtime and access controls.
- **Developer-friendly REST APIs:** the adapter sends policy names and values rather than implementing cipher/provider setup for every operation.
- **Reusable protection services:** deploy CRDP beside the adapter or share an independently hosted CRDP backend across authorized consumers.

See [Thales CRDP product information](https://cpl.thalesgroup.com/encryption/ciphertrust-restful-data-protection). The examples focus on format-preserving protection; supported behavior depends on your CRDP version and configured policy.

## Integration overview

```text
Snowflake SQL -> API Gateway -> Java adapter -> CRDP -> CipherTrust Manager
                                               |
                               local sidecar OR shared backend
```

Snowflake sends function arguments in batched JSON rows. The Java adapter maps them to CRDP’s `/v1/protectbulk` or `/v1/revealbulk` APIs, then maps results back to Snowflake. CipherTrust Manager supplies centralized policy/key management and CRDP registration; CRDP executes the protection/reveal operations.

The Snowpark Container Services (SPCS) alternative uses a native Snowflake **service function** and a Spring Boot adapter in a separate project. It does not use this GCP external-function gateway path. Deployment choices are described below.

“Bulk” refers to the API operation, not the number of SQL arguments. One SQL argument can process an entire column; a two-argument reveal function can carry ciphertext and its version for every row. A bulk API also accepts a single-row test.

## Classes and responsibilities

| Class | Role |
| --- | --- |
| [ThalesGCPSnowCRDPBulkFPE.java](src/main/java/com/example/ThalesGCPSnowCRDPBulkFPE.java) | **Recommended CRDP adapter.** Calls bulk REST protect/reveal APIs; supports request settings, Snowflake user context, internal/external metadata, and per-row external versions. Default Maven and container entry point. |
| [CMUserSetHelper.java](src/main/java/com/example/CMUserSetHelper.java) | CipherTrust Manager helper for authentication, user-set membership queries, and adding users individually or from a file. Not a Snowflake HTTP handler. Separate lookup calls in the general handlers are currently commented out. |
| [CustomException.java](src/main/java/com/example/CustomException.java) | Shared exception with a message and integer error code. It does not itself set an HTTP status or create a Snowflake response. |
| [ThalesGCPSnowCADPBulkFPE.java](src/main/java/com/example/ThalesGCPSnowCADPBulkFPE.java) | Alternative direct CADP for Java integration using `NAECipher.doFinalBulk` for FPE encryption/decryption in chunks. Retains environment-driven configuration. |
| [ThalesGCPSnowCADPFPE.java](src/main/java/com/example/ThalesGCPSnowCADPFPE.java) | Direct CADP example applying Java `Cipher.doFinal` to individual values through `IngrianProvider`. Does not use the SDK bulk operation. |

The old non-bulk CRDP handler is retired outside the compiled source tree; see [legacy archive notes](archive/legacy/README.md). Additional CADP operation/data-type examples have not been brought into parity with the updated CRDP handler.

## CRDP integration and recommended SQL usage

### Settings and reveal identity

- SQL `HEADERS` become `sf-custom-*` headers. They override matching environment fallbacks.
- `mode` selects `protectbulk` or `revealbulk`; `protection-profile` selects the policy. The environment name remains `protection_profile`.
- `CRDPIP` and `CRDPPORT` select the CRDP API destination. Sidecar deployments use `localhost` and `8090`.
- Reveal requires `CONTEXT_HEADERS = (CURRENT_USER)`. The handler trims and lowercases the Snowflake username before passing it to CRDP. There is no default reveal username.
- Snowflake function privileges control who can invoke reveal; CRDP evaluates the forwarded user against its access policy. The user header is not a replacement for gateway/IAM authentication.

See the [CRDP configuration reference](docs/reference/crdp-configuration-reference.md) for all supported settings and precedence. Snowflake distinguishes [constant custom headers from dynamic context headers](https://docs.snowflake.com/en/sql-reference/sql/create-external-function).


### SQL examples and demonstrations

| File | Contents and intended use |
| --- | --- |
| [Sample function definitions](deploy/sql/sample-sql-function-create..sql) | Character/numeric policy examples, internal/external functions, two-argument external reveal, schema/role examples, and an API integration allowlist example. The filename intentionally retains its current double period. |
| [Demo and smoke-test SQL](deploy/sql/sample-sql-for-demo.sql) | Example plaintext/protected tables, separate metadata columns, and views that reveal selected fields. Useful for planning a demo using synthetic data. |
| [Basic protect/reveal definitions](deploy/sql/snowflake.sql) | Smaller starting example and round-trip queries. |
| [Version-aware function definitions](deploy/sql/snowflake-with-version.sql) | Focused one- and two-argument definitions; replace the external-policy placeholder. |
| [CURRENT_USER reveal example](deploy/sql/snowflake-current-user.sql) | Single-argument external reveal with a fixed sample version and dynamic user context. |

**Adapt these samples before execution.** They contain concrete gateway URLs, integration names, policies, databases, roles, and sample versions. The two broad demo files also contain draft-style headings/comments, schema/grant inconsistencies, and SQL statement issues; they are not a validated run-all installation. Align `SF_TUTS.GCP` versus `SF_TUTS.PUBLIC`, review statement separators, and remove stray punctuation. Default metadata values such as `1001000`/`1002000` are demonstration values, not automatic discovery of CRDP’s returned version.

`CREATE OR REPLACE`, GRANT, and ALTER statements affect your environment. For `API_ALLOWED_PREFIXES`, preserve every existing entry you still need: SET replaces the list.

## Deployment options

Start with the illustrated [deployment architecture options](docs/architecture/deployment-architecture-options.md), then choose the topology and guide below.

Repository documentation links use Markdown pages and SVG diagrams so they render directly on GitHub. The HTML versions remain available in `docs/architecture/html/` for local browser viewing and printing; GitHub Pages would be needed to host their full interactive presentation.

| Option | How it works | Choose it when / tradeoff |
| --- | --- | --- |
| [Cloud Run with CRDP sidecar](docs/architecture/cloud-run-sidecar-architecture.md) | Each Cloud Run instance contains the Java adapter and a local CRDP container. Java uses localhost. | Simple local hop and coordinated startup. Java and CRDP counts scale **one-to-one**; you can size containers separately but cannot scale their counts independently. |
| [Shared CRDP service](docs/architecture/shared-crdp-architecture.md) | Java adapters call a shared network endpoint backed by independently hosted CRDP capacity. CRDP may run on VMs, a separate managed service, or another approved platform. | Reuse backend capacity and scale it independently. Plan network authentication/TLS, routing, availability, and capacity. “Shared” does not mean CRDP stops being containerized. |
| [Snowpark Container Services](docs/architecture/snowpark-container-services-architecture.md) | Separate Spring Boot adapter and CRDP services, private endpoints/internal DNS, native SQL service functions. | Snowflake-centric operations and independently sized services. Uses the neighboring SPCS implementation, not the Java invoker container from this repository. |

Cloud Run and SPCS expose supported runtime controls, not direct Kubernetes cluster administration. Neither topology is inherently faster, cheaper, or production-certified; measure representative workloads and account for registration, licensing, availability, and idle capacity.

### Deployment guides: which document should I use?

| Guide | Start here if… |
| --- | --- |
| [Simple new sidecar deployment](docs/deployment/sidecar-new-deployment.md) | **Recommended fresh-start walkthrough:** create Java + CRDP together in the first revision and a new gateway from a complete OpenAPI document. No merging or Python scripts. Includes API integration CREATE/ALTER steps and SQL. |
| [Consolidated history-based commands](docs/deployment/sidecar-deployment-commands.md) | Preserve an existing gateway, recover/merge its routes if necessary, convert an existing Java service, or update only the Java image. Includes validation and rollback. |
| [Sidecar deployment details](docs/deployment/deploy-crdp-sidecar.md) | Understand the generator-based conversion, registration secret, startup dependencies, ports, sizing, and later updates. |
| [General GCP deployment guide](docs/deployment/deploy-snowflake-udffunctions-gcp.md) | Deploy the adapter with a separately reachable CRDP host, choose source/function versus JAR-container packaging, or review gateway and integration details. |
| [CRDP configuration reference](docs/reference/crdp-configuration-reference.md) | Look up headers/environment precedence, CURRENT_USER, metadata versions, and which files/settings belong to each container. |

The shared-service HTML is an architecture/migration outline, not a tested managed-HTTPS backend installer. The current GCP handler constructs plain HTTP CRDP URLs and does not inject backend Google identity tokens. An authenticated HTTPS Cloud Run CRDP backend requires client or supported platform changes; changing CRDPIP alone is insufficient.

The documented CRDP 1.3.1 sidecar uses **Java ingress 8181**, **CRDP API 8090**, and **CRDP health 8080**. Java waits for CRDP health before starting. Minimum-one/continuous-CPU settings incur idle charges. Check version-specific startup, registration-token reuse, and persistence requirements when selecting CRDP versions or scaling.

### Repository layout

```text
docs/
  architecture/          GitHub-friendly architecture Markdown
    html/                Interactive browser versions
    images/              SVG diagrams and PNGs
  deployment/            New/existing deployment walkthroughs
  reference/             Configuration and supporting technical notes
  historical/            Preserved earlier examples, notes, and artifacts
deploy/
  sql/                   Function definitions and demo SQL
  gateway/               OpenAPI route fragments
  config/                Environment templates and configuration
  scripts/               Deployment/recovery Python utilities
  tests/                 Utility tests and Java smoke-test runner
  jar-container/         Unchanged Docker build context
archive/legacy/          Retired implementation reference
```

Run deployment/build commands from the repository root unless a guide explicitly
changes directory. See the [file-move inventory](docs/reference/file-move-inventory.csv)
for every relocated file; no original files were deleted. Historical examples
are preserved as references, not the recommended installation path.

### Container and gateway example files

| File | Purpose |
| --- | --- |
| [jar-container/Dockerfile](deploy/jar-container/Dockerfile) | Packages the current function.jar with a Java 17 JRE and Google Java invoker. Starts `ThalesGCPSnowCRDPBulkFPE` on Cloud Run’s PORT. Invoker 1.3.1 and CRDP image 1.3.1 are independent version pins. |
| `deploy/jar-container/function.jar` | Staged build artifact. Refresh it from the current Maven output before building an image; its presence alone does not prove source parity. |
| [jar-container/.dockerignore](deploy/jar-container/.dockerignore) and [.gcloudignore](deploy/jar-container/.gcloudignore) | Limit build/upload content to the Dockerfile, JAR, and required ignore files. Environment samples are not baked into the image by this Dockerfile. |
| [jar-container/env.yaml](deploy/jar-container/env.yaml) | Earlier environment example. Review all values and missing newer settings before use; prefer the neutral template below. |
| [env.example.yaml](deploy/config/env.example.yaml) | Editable environment-fallback template. Keep deployment-specific configuration separate from the image and use secret references for tokens/credentials. |
| [gateway-additions.example-orig.yaml](deploy/gateway/gateway-additions.example-orig.yaml) | Placeholder-based OpenAPI **fragment** showing JWT issuer/JWKS/audience and protect/reveal backend routes. Useful when extending an existing gateway. Not a complete replacement spec; merge under existing keys without duplicating them. |
| [gateway-additions.example.yaml](deploy/gateway/gateway-additions.example.yaml) | Working counterpart containing example deployment values. Review and replace those values rather than copying them into a new environment unchanged. |

The fresh-start sidecar guide generates a complete OpenAPI file instead of using the fragment. Snowflake JWT identity/audience authenticate to the gateway; the gateway’s backend service account invokes Cloud Run. API integration allowed prefixes refer to gateway URLs, not the backend URL.

## Python utilities

Python is deployment tooling here, not part of the running Java or CRDP containers.

| Script | Purpose | Required? |
| --- | --- | --- |
| [prepare-crdp-sidecar.py](deploy/scripts/prepare-crdp-sidecar.py) | Converts a local, single-container service export into two-container YAML with the working ports, probes, secrets, and environment string handling. Generates configuration; does not deploy it. | Only for the generator-based conversion path; requires PyYAML. Not needed by the fresh-start guide or a Java image-only update. |
| [recover-openapi.py](deploy/scripts/recover-openapi.py) | Recovers embedded OpenAPI documents from FULL API config exports, including JSON saved with a .yml extension. Keeps configs separate and preserves existing outputs. | Only when the original active gateway spec is unavailable. PyYAML is needed for YAML-formatted input exports. |
| [test-prepare-crdp-sidecar.py](deploy/tests/test-prepare-crdp-sidecar.py) | Local tests of sidecar YAML preparation. | Developer verification only; requires PyYAML. |
| [test-recover-openapi.py](deploy/tests/test-recover-openapi.py) | Local tests of config recovery and output preservation. | Developer verification only. |

### External metadata: prefer the two-argument reveal functions

**When a CRDP policy uses external metadata, store each protected value’s matching external version and pass both to reveal.** Prefer:

- `THALES_GCP_CRDP_EXTERNAL_REVEALBULK_CHAR_WITH_VERSION(ciphertext, external_version)`
- `THALES_GCP_CRDP_EXTERNAL_REVEALBULK_NBR_WITH_VERSION(ciphertext, external_version)`

For example, after creating the functions in your selected schema:

```sql
SELECT
  SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_REVEALBULK_CHAR_WITH_VERSION(
    email, email_header::VARCHAR
  )::VARCHAR AS email,
  SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_REVEALBULK_NBR_WITH_VERSION(
    creditcard::VARCHAR, creditcard_header::VARCHAR
  )::VARCHAR AS creditcard
FROM customers_protected;
```

Use the actual schema and matching column names. The sample NBR function also accepts VARCHAR inputs; its policy determines the protection format. Choose the result cast for your application, preserving leading zeros where necessary.

This keeps reveal correct when rows contain different versions, including across rotations. The second argument overrides the request-wide `keymetadata` fallback. A fixed header version is suitable only when every value uses that version; it is not a substitute for retaining the actual version with each ciphertext. The supplied STRICT definitions return NULL when either argument is NULL.

Internal-metadata policies use the single ciphertext argument because the metadata travels with the protected value. Do not mix internal and external policy modes. **Current limitation:** the adapter’s protect result does not yet return CRDP’s separate external version to Snowflake; version capture/storage must be supplied by your ingestion workflow or added to the adapter.


## CADP integration alternatives

The CADP examples use the SDK/provider directly, with `mode=encrypt` or `decrypt`, `datatype`, `CMUSER`, `CMPWD`, and classpath `CADP_for_JAVA.properties`. The bulk class also reads `BATCHSIZE`. The general examples use the sample key name `testfaas` in source; configure the appropriate key and connection settings for your environment.

Selecting a CADP handler requires changing the function/invoker target. These examples retain their original configuration and have not received the CRDP header/context enhancements or equivalent verification. Use them when evaluating a direct SDK approach; start with CRDP for the policy-driven REST integration described above.

## Build and local verification

The Maven project targets Java 17. With JDK 17 or a newer JDK capable of targeting Java 17, run from the repository root:

```powershell
mvn clean package '-Dmaven.test.skip=true'
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
& ./deploy/tests/test-headers.ps1
if ($LASTEXITCODE -ne 0) { throw 'CRDP smoke tests failed' }
Copy-Item target/CADP-SNOW-GCP-UDF-0.0.2-SNAPSHOT-jar-with-dependencies.jar deploy/jar-container/function.jar -Force
Get-FileHash deploy/jar-container/function.jar -Algorithm SHA256
```



