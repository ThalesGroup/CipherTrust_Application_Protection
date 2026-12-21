# CRDP adapter configuration reference

Applies to `ThalesGCPSnowCRDPBulkFPE` in this repository. The CADP examples and
neighboring Spring Boot/SPCS project have different configuration contracts.
For deployment commands choose the [new sidecar guide](../deployment/sidecar-new-deployment.md)
or [existing-deployment procedure](../deployment/sidecar-deployment-commands.md).

## Request settings

In Snowflake, define custom settings in HEADERS. Snowflake adds `sf-custom-` to
the wire names. The adapter matches headers case-insensitively and reads them
before environment variables. A present blank/duplicate header fails validation
instead of falling back. Enum values are normalized; policy names and versions
preserve case after trimming. Never put registration tokens or credentials in
SQL headers.

| SQL header | Environment name | Accepted value / behavior |
| --- | --- | --- |
| `mode` | `mode` | `protectbulk` or `revealbulk`. |
| `datatype` | `datatype` | `char`, `charint`, or `nbr`. This is adapter data handling; policy selects the protection method. |
| `protection-profile` | `protection_profile` | Nonblank CRDP policy name; case preserved. Use hyphens in the SQL header name. |
| `keymetadatalocation` | `keymetadatalocation` | `internal` or `external`; match the policy and protected data. |
| `keymetadata` | `keymetadata` | Request-wide external-version fallback for one-argument external reveal. Not required for internal mode or two-argument reveal with valid versions. |
| `showrevealinternalkey` | `showrevealinternalkey` | `yes`/`no`; defaults to `yes`. Keep yes for ordinary internal-metadata round trips. |
| `returnciphertextforuserwithnokeyaccess` | Same name | `yes`/`no`; selects existing access-error fallback logic. Not a general-purpose error recovery guarantee. |
| `usersetlookup` | `usersetlookup` | `yes`/`no` is parsed; the separate Java user-set lookup is disabled. |
| `BATCHSIZE` | `BATCHSIZE` | Positive integer, capped at 10000. Java-to-CRDP chunk size; separate from Snowflake MAX_BATCH_ROWS. |
| `CRDPIP` | `CRDPIP` | Host/IP only, without scheme, port, path, query, or credentials. Bracket IPv6 addresses. Sidecar: `localhost`. |
| `CRDPPORT` | `CRDPPORT` | Integer 1..65535; defaults to 8090. Sidecar API: 8090. |

All settings except keymetadata, showrevealinternalkey, and CRDPPORT require an
explicit header or environment value. keymetadata becomes necessary for
external reveal when no second version argument is supplied. Defaulting one
setting does not supply other required settings.

## Reveal user context

Add outside the HEADERS list:

```sql
CONTEXT_HEADERS = (CURRENT_USER)
```

Snowflake sends `sf-context-current-user`. The adapter requires exactly one
nonblank value for reveal, trims it, and applies `toLowerCase(Locale.ROOT)`.
There is no hardcoded or environment username fallback. Protect does not require
this header; including it on both definitions is harmless.

A Google identity token authenticates direct Cloud Run calls. The reveal user
context selects the identity passed into CRDP policy evaluation; it does not
replace gateway/Cloud Run authentication. Direct test clients must explicitly
supply that context header as well as their authentication credentials.

## Prefer per-row external versions

Use the two-argument functions in
[the sample definitions](../../deploy/sql/sample-sql-function-create..sql):

```sql
THALES_GCP_CRDP_EXTERNAL_REVEALBULK_CHAR_WITH_VERSION(ciphertext, external_version)
THALES_GCP_CRDP_EXTERNAL_REVEALBULK_NBR_WITH_VERSION(ciphertext, external_version)
```

These are two VARCHAR arguments, even for the NBR-named sample. Store the actual
version alongside ciphertext. On external reveal, precedence is:

1. Explicit second argument for that row.
2. keymetadata custom header, for a one-argument row.
3. keymetadata environment fallback, for a one-argument row.

A supplied second argument must be a nonblank string; it does not silently fall
back when invalid. STRICT SQL definitions return NULL when either argument is
NULL. Two arguments are rejected for protect or internal reveal. A fixed header
cannot vary by row, so it is unsuitable for mixed-version data. Column defaults
in the demo SQL are examples only. The current protect result omits the separate
external version, so its capture/storage is an explicit ingestion responsibility.

## Runtime, gateway, and sidecar settings

| Layer | Relevant settings |
| --- | --- |
| Java container | CRDP request/env options above; ingress uses Cloud Run PORT. In the sidecar example PORT is 8181. |
| CRDP container | KEY_MANAGER_HOST, registration-token secret, SERVER_MODE, and CRDP_PORT. CRDP_PORT is different from Java's CRDPPORT. |
| CRDP 1.3.1 sidecar ports | API 8090; GET /healthz on 8080; Java ingress/probe 8181. |
| Gateway | Snowflake issuer/JWKS and audience; backend address/jwt_audience use Cloud Run's service URL. |
| Snowflake integration | API_ALLOWED_PREFIXES must allow the actual gateway routes. Preserve all retained entries when altering the list. |

The current Java CRDP client constructs plain `http://host:port/v1/...` URLs.
It does not implement configurable HTTPS or Google backend ID-token injection.
See [shared backend architecture](../architecture/shared-crdp-architecture.md) for the additional
work required by an authenticated managed HTTPS backend.

No Python utility runs inside the deployed containers. The fresh-start guide
writes YAML directly. `prepare-crdp-sidecar.py` is optional generation tooling
for converting a local one-container export, and `recover-openapi.py` is optional
recovery tooling for an existing gateway spec.

References: [Snowflake external function headers and context](https://docs.snowflake.com/en/sql-reference/sql/create-external-function),
[sidecar deployment details](../deployment/deploy-crdp-sidecar.md).
