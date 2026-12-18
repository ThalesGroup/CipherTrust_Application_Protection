# Consolidated Cloud Run + CRDP sidecar deployment commands

For a new service and gateway with both containers from the start, use the
shorter [new-deployment guide](sidecar-new-deployment.md) instead.

Reconciled 17 December 2026 with `histtory10-15-26-clean.txt`, the current
Dockerfile/generator, and the final working configuration in this chat.
The history is evidence of the sequence, not a script to execute unchanged.
This file removes line numbers, duplicate builds, failed attempts, old image
iterations, and pasted tokens. The original history is unchanged.

Run one section at a time. Bash blocks run in Cloud Shell; PowerShell runs on
Windows; SQL runs in Snowflake. Do not execute this whole file as a shell script.
Replace placeholders before use. Stop on any failed command. This procedure
has been checked locally but has not been executed against your cloud account.

## Files and Python requirements

Upload the directory layout below into your Cloud Shell working directory,
which is assumed to be `$HOME` in the commands:

```text
deploy/
  jar-container/
    Dockerfile
    function.jar
    .dockerignore
    .gcloudignore
  config/
    env.yaml                     # environment fallbacks, if bootstrapping
  scripts/
    prepare-crdp-sidecar.py       # first conversion only; requires PyYAML
    recover-openapi.py            # only if active OpenAPI must be recovered
  gateway/
    gateway-additions.example.yaml # template for merging new routes
```

`test-prepare-crdp-sidecar.py` and `test-recover-openapi.py` are developer tests;
they are not required in Cloud Shell or in the running containers. The Java
Dockerfile runs the JAR/invoker, not Python. If the sidecar is already deployed
and only Java code changes, skip to section 9 after building/uploading the JAR.
No Python file is needed for that update.

## 1. Build and stage the current JAR (Windows PowerShell)

From the repository root:

```powershell
mvn clean package '-Dmaven.test.skip=true'
if ($LASTEXITCODE -ne 0) { throw 'Maven build failed' }
& ./deploy/tests/test-headers.ps1
if ($LASTEXITCODE -ne 0) { throw 'Header smoke tests failed' }
Copy-Item -LiteralPath 'target/CADP-SNOW-GCP-UDF-0.0.2-SNAPSHOT-jar-with-dependencies.jar' -Destination 'deploy/jar-container/function.jar' -Force
Get-FileHash -Algorithm SHA256 deploy/jar-container/function.jar
```

Upload to `~/deploy/jar-container/function.jar`, not `~/deploy/function.jar`.
Include the current Dockerfile: both invoker artifact references use **1.3.1**.
The Java invoker version is separate from the CRDP image version.

## 2. Set the Cloud Shell session and build Java

The project in the cleaned history was anonymized. Use your actual project ID.
The historical real project in this chat was `cpl-sales-l-app-us-01`.

```bash
cd ~
export PROJECT_ID='REPLACE_WITH_ACTUAL_PROJECT_ID'
export REGION='us-central1'
export SERVICE='thalesgcpsnowcrdpbulkfpe'
export API_ID='demo-api-id-for-external-function1'
export GATEWAY_ID='echo1'
export GATEWAY_REGION='us-central1'
export REPOSITORY='snowflake-functions'
export DEPLOY_ID="$(date -u +%Y%m%d-%H%M%S)"
export JAVA_IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPOSITORY}/crdp-bulk:sidecar-${DEPLOY_ID}"
mkdir -p deploy

gcloud config set project "$PROJECT_ID"
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com apigateway.googleapis.com \
  servicemanagement.googleapis.com servicecontrol.googleapis.com \
  secretmanager.googleapis.com --project="$PROJECT_ID"
```

Create the Docker repository only if it does not already exist. If describe fails
because of permissions rather than absence, resolve access instead of creating.

```bash
gcloud artifacts repositories describe "$REPOSITORY" \
  --project="$PROJECT_ID" --location="$REGION"
# ONLY if absent:
# gcloud artifacts repositories create "$REPOSITORY" --project="$PROJECT_ID" \
#   --repository-format=docker --location="$REGION"

sha256sum deploy/jar-container/function.jar
# Compare with the Windows hash from section 1.
printf '%s\n' "$JAVA_IMAGE"
gcloud builds submit ./deploy/jar-container \
  --project="$PROJECT_ID" --tag="$JAVA_IMAGE"
```

## 3. Inspect the existing service; bootstrap only if absent

```bash
gcloud run services describe "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --format='yaml(metadata.name,spec.template.spec.serviceAccountName,spec.template.spec.containers.name,status.traffic)'
```

If it exists, retain its runtime identity and environment. If it has two
containers already, use section 9 rather than the conversion in section 6.

Only for an absent service, prepare `deploy/config/env.yaml` from `env.example.yaml`.
Set real policy/host fallbacks. For a sidecar-only bootstrap, CRDPIP may be
`localhost` and CRDPPORT `8090`: Java can start before CRDP is attached, but do
not query it until conversion finishes. Quote YAML values such as yes/no and
numbers. Select an authorized runtime service account; do not copy a project
number from the history into another project.

```bash
# ONLY if the Java service does not exist:
export RUNTIME_SA='REPLACE_WITH_RUNTIME_SERVICE_ACCOUNT_EMAIL'
gcloud run deploy "$SERVICE" --project="$PROJECT_ID" --region="$REGION" \
  --image="$JAVA_IMAGE" --no-allow-unauthenticated \
  --service-account="$RUNTIME_SA" --env-vars-file=./deploy/config/env.yaml \
  --memory=512Mi --timeout=120s --concurrency=1
```

The initial Java-only service may use 8080. Conversion moves Java to 8181.

## 4. Preserve the selected gateway and recover its identity/spec

### Optional: create a dedicated integration before building the gateway

If reusing `my_gcp_integration`, skip CREATE and keep its identity/audience.
For a fresh integration, run this once using ACCOUNTADMIN or a role with
CREATE INTEGRATION. Use a new name; do not CREATE OR REPLACE a working integration.

```sql
CREATE API INTEGRATION my_gcp_crdp_sidecar_integration
  API_PROVIDER = google_api_gateway
  GOOGLE_AUDIENCE = 'thales-crdp-sidecar'
  API_ALLOWED_PREFIXES = ('https://deployment-pending.invalid/')
  ENABLED = FALSE;

DESC API INTEGRATION my_gcp_crdp_sidecar_integration;
```

The reserved `.invalid` URL is a temporary nonworking prefix: the integration
stays disabled until the gateway hostname is known. This resolves the ordering:
CREATE/DESC first supplies Snowflake's identity for gateway JWT configuration;
ALTER later supplies the final endpoint URLs and enables invocation.

Copy API_GCP_SERVICE_ACCOUNT into SNOWFLAKE_SA and use the exact audience
`thales-crdp-sidecar` for SNOWFLAKE_AUDIENCE / OpenAPI x-google-audiences.
The issuer and JWKS URI use that Snowflake identity. Backend jwt_audience is
still the Cloud Run URL, not this audience. Use
`API_INTEGRATION = my_gcp_crdp_sidecar_integration` in every new external function
instead of the reused integration name shown in the examples below.



```bash
gcloud api-gateway gateways list --project="$PROJECT_ID" \
  --format='table(name,defaultHostname,apiConfig)'
export ACTIVE_CONFIG_PATH="$(gcloud api-gateway gateways describe "$GATEWAY_ID" \
  --location="$GATEWAY_REGION" --project="$PROJECT_ID" --format='value(apiConfig)')"
export ACTIVE_CONFIG="${ACTIVE_CONFIG_PATH##*/}"
export GATEWAY_SA="$(gcloud api-gateway api-configs describe "$ACTIVE_CONFIG" \
  --api="$API_ID" --project="$PROJECT_ID" --format='value(gatewayServiceAccount)')"
export GATEWAY_SA="${GATEWAY_SA##*/}"
printf 'Active config: %s\nGateway backend identity: %s\n' "$ACTIVE_CONFIG_PATH" "$GATEWAY_SA"
# STOP if the API ID does not match the active path or the identity is blank/not an email.

export EXPORT_FILE="deploy/gateway-active-${DEPLOY_ID}.yml"
gcloud api-gateway api-configs describe "$ACTIVE_CONFIG" --api="$API_ID" \
  --project="$PROJECT_ID" --view=FULL --format=json > "$EXPORT_FILE"
```

If you already have the correct merged OpenAPI document, retain it and skip
recovery and set `export MERGED_SPEC='deploy/openapi.echo1-crdp.yaml'`
(or your actual reviewed merged path) before section 7. Otherwise recover only
the chosen export, not all unrelated configs:

```bash
python3 -m pip install --user PyYAML
python3 deploy/scripts/recover-openapi.py "$EXPORT_FILE"
export RECOVERED_SPEC="deploy/recovered-openapi/gateway-active-${DEPLOY_ID}--1.yaml"
export MERGED_SPEC="deploy/openapi.${GATEWAY_ID}-crdp-${DEPLOY_ID}.yaml"
cp -n "$RECOVERED_SPEC" "$MERGED_SPEC"
vi "$MERGED_SPEC"
```

In vi, merge the two new paths and the unique security definition from
`deploy/gateway/gateway-additions.example.yaml` under the existing YAML keys. Do not
append duplicate `paths:`/`securityDefinitions:` sections. If already present,
inspect the routes instead of adding duplicates. FULL resource JSON is not
itself an OpenAPI document. Back up all existing configs if desired, but only
the selected gateway's active spec is the basis for this update.

In Snowflake, run `DESC API INTEGRATION my_gcp_integration;` and retain its
`API_GCP_SERVICE_ACCOUNT`, `GOOGLE_AUDIENCE`, and all allowed prefixes. Configure
the OpenAPI issuer/JWKS from that Snowflake account identity and keep its audience.
The gateway backend identity above is a different service account.

## 5. Mirror CRDP and prepare its registration secret

```bash
export CRDP_IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPOSITORY}/crdp:1.3.1"
gcloud auth configure-docker "${REGION}-docker.pkg.dev"
docker pull thalesciphertrust/ciphertrust-restful-data-protection:1.3.1
docker tag thalesciphertrust/ciphertrust-restful-data-protection:1.3.1 "$CRDP_IMAGE"
docker push "$CRDP_IMAGE"
```

This preserves the history's pinned CRDP version, not a claim it is the latest.
For a new secret, prompt for the token; never paste a literal token into commands:

```bash
# ONLY if crdp-registration-token does not exist:
read -rsp 'CRDP registration token: ' CRDP_REG_TOKEN
printf '\n'
printf '%s' "$CRDP_REG_TOKEN" | gcloud secrets create crdp-registration-token \
  --project="$PROJECT_ID" --replication-policy=automatic --data-file=-
unset CRDP_REG_TOKEN
export SECRET_VERSION='1'
```

For an existing working secret, skip creation and select its actual enabled
version. If rotating, read the token again, use `gcloud secrets versions add
crdp-registration-token --project="$PROJECT_ID" --data-file=-` with the same
printf pipeline, unset the variable, and select the returned version number.

```bash
gcloud secrets versions list crdp-registration-token --project="$PROJECT_ID"
# Set this to the selected enabled version, including after rotation:
export SECRET_VERSION='REPLACE_WITH_ENABLED_VERSION_NUMBER'
export RUNTIME_SA="$(gcloud run services describe "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" \
  --format='value(spec.template.spec.serviceAccountName)')"
printf '%s\n' "$RUNTIME_SA"
# STOP if blank; resolve the effective runtime identity before granting access.
gcloud secrets add-iam-policy-binding crdp-registration-token \
  --project="$PROJECT_ID" --member="serviceAccount:$RUNTIME_SA" \
  --role=roles/secretmanager.secretAccessor
```

## 6. Convert the Java-only service to sidecar

Only for a service whose export contains ONE Java container:

```bash
export BEFORE_SPEC="deploy/service.before-sidecar-${DEPLOY_ID}.yaml"
export SIDECAR_SPEC="deploy/service.sidecar-${DEPLOY_ID}.yaml"
export PREVIOUS_REVISION="$(gcloud run services describe "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" --format='value(status.latestReadyRevisionName)')"
gcloud run services describe "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --format=export > "$BEFORE_SPEC"
export KEY_MANAGER_HOST='REPLACE_WITH_CIPHERTRUST_MANAGER_HOST'
python3 -m pip install --user PyYAML
python3 deploy/scripts/prepare-crdp-sidecar.py "$BEFORE_SPEC" \
  --java-image="$JAVA_IMAGE" --crdp-image="$CRDP_IMAGE" \
  --key-manager-host="$KEY_MANAGER_HOST" --secret-version="$SECRET_VERSION" \
  --crdp-port=8090 --output="$SIDECAR_SPEC"
vi "$SIDECAR_SPEC"
```

The current generator includes the fixes that were made manually in the history:

| Item | Final working setting |
| --- | --- |
| Java ingress and TCP startup probe | 8181 |
| CRDP API | 8090 |
| CRDP HTTP startup probe | GET /healthz on 8080 |
| Java connection fallback | CRDPIP=localhost; CRDPPORT=8090 |
| Environment YAML values | Strings, including yes/no and numeric values |
| Startup dependency | Java waits for CRDP health |
| Starting sizing | CRDP 1 CPU/1 GiB, minimum 1, maximum 2, concurrency 1 |
| CPU/billing | Instance-based/continuous CPU; idle charges apply |

The generator preserves existing Java resources, identity, and networking,
removes the fixed revision name, and targets all traffic to the new revision.
It refuses an existing output file or an already multi-container input.
It preserves the original Java container name if present; record that name for
later updates rather than assuming every exported service names it `java`.

```bash
gcloud run services replace "$SIDECAR_SPEC" \
  --project="$PROJECT_ID" --region="$REGION"
export RUN_URL="$(gcloud run services describe "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" --format='value(status.url)')"
gcloud run services logs read "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --freshness=30m --limit=100
```

All containers scale as a pair. Check token reuse and persistent-state needs;
this procedure does not guarantee a fixed CRDP client or licensing count.

## 7. Connect API Gateway (only if routing needs to be added/changed)

If the working gateway already routes to this same service, skip config creation
and update. A Java image-only change needs no new gateway configuration.

```bash
gcloud run services add-iam-policy-binding "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" \
  --member="serviceAccount:$GATEWAY_SA" --role=roles/run.invoker
printf '%s\n' "$RUN_URL"
vi "$MERGED_SPEC"
```

In both new operations use RUN_URL for backend address and jwt_audience,
`path_translation: CONSTANT_ADDRESS`, and deadline 120. Do not substitute the
Snowflake audience for the backend audience. Keep all existing routes.

```bash
export NEW_CONFIG="echo1-crdp-bulk-${DEPLOY_ID}"
gcloud api-gateway api-configs create "$NEW_CONFIG" --api="$API_ID" \
  --project="$PROJECT_ID" --openapi-spec="$MERGED_SPEC" \
  --backend-auth-service-account="$GATEWAY_SA"
gcloud api-gateway gateways update "$GATEWAY_ID" --api="$API_ID" \
  --api-config="$NEW_CONFIG" --location="$GATEWAY_REGION" --project="$PROJECT_ID"
export GATEWAY_HOST="$(gcloud api-gateway gateways describe "$GATEWAY_ID" \
  --location="$GATEWAY_REGION" --project="$PROJECT_ID" --format='value(defaultHostname)')"
printf '%s\n' "$GATEWAY_HOST"
```

## 8. Define Snowflake functions and verify

### A. Reuse an existing integration: preserve every existing prefix

Run this in Snowflake, not Cloud Shell:

```sql
DESC API INTEGRATION my_gcp_integration;
```

Copy ALL current API_ALLOWED_PREFIXES entries. Replace the sample existing
entry below with that complete list, then add the two actual gateway routes.
**SET replaces the entire list; it does not append.** Omitted existing entries
can break other external functions. Keep GOOGLE_AUDIENCE and the identity unchanged.

```sql
-- EXAMPLE: replace the existing-entry placeholder with ALL current entries.
ALTER API INTEGRATION my_gcp_integration SET
  API_ALLOWED_PREFIXES = (
    'https://REPLACE_WITH_EXISTING_ALLOWED_PREFIX',
    'https://YOUR_GATEWAY_HOST/thales-gcp-crdp-protectbulk-char',
    'https://YOUR_GATEWAY_HOST/thales-gcp-crdp-revealbulk-char'
  );
```

An already-allowed gateway-wide prefix may cover both routes without an ALTER.
Route prefixes restrict invocation more narrowly. Allowed prefixes refer to the
GATEWAY URLs, not the Cloud Run backend URL. Use plain HTTPS strings without
Markdown formatting, escaped colons, or spaces.

### B. Enable the dedicated integration created earlier

Use this alternative ONLY for the new, previously disabled integration. Its
placeholder prefix can be replaced because it has no old routes to preserve:

```sql
ALTER API INTEGRATION my_gcp_crdp_sidecar_integration SET
  API_ALLOWED_PREFIXES = (
    'https://YOUR_GATEWAY_HOST/thales-gcp-crdp-protectbulk-char',
    'https://YOUR_GATEWAY_HOST/thales-gcp-crdp-revealbulk-char'
  )
  ENABLED = TRUE;

DESC API INTEGRATION my_gcp_crdp_sidecar_integration;
```

If this integration has since acquired other routes, preserve their prefixes too.
Use your actual gateway hostname in the statements above and in the function URLs.
A role creating the functions needs USAGE on the selected integration, for example:

```sql
-- Replace this role name and choose the integration from A or B.
GRANT USAGE ON INTEGRATION my_gcp_integration
  TO ROLE REPLACE_WITH_FUNCTION_CREATOR_ROLE;
```

For option B substitute `my_gcp_crdp_sidecar_integration` in that grant and in
all API_INTEGRATION clauses below. Run CREATE/DESC before creating the gateway,
then this final ALTER after its hostname is known. If gateway JWT configuration
used the wrong identity/audience, updating prefixes alone will not repair it.

Use `deploy/sql/snowflake.sql` with your actual gateway hostname and these changes:
`CRDPIP='localhost'`, `CRDPPORT='8090'`, and the actual policy. The reveal function
must have `CONTEXT_HEADERS = (CURRENT_USER)` outside HEADERS. Java lowercases
that user for CRDP. The original gateway route names do not need to match newly
chosen SQL function names.

The complete internal-metadata round-trip DDL follows. Replace both gateway
host placeholders before executing in Snowflake. Adapt the policy if needed.

```sql
CREATE OR REPLACE EXTERNAL FUNCTION "thales-gcp-crdp-protectbulk-char" (b VARCHAR)
  RETURNS VARIANT
  RETURNS NULL ON NULL INPUT
  VOLATILE
  API_INTEGRATION = my_gcp_integration
  HEADERS = (
    'CRDPIP' = 'localhost',
    'CRDPPORT' = '8090',
    'mode' = 'protectbulk',
    'datatype' = 'char',
    'protection-profile' = 'char-internal',
    'keymetadatalocation' = 'internal',
    'showrevealinternalkey' = 'yes',
    'returnciphertextforuserwithnokeyaccess' = 'no',
    'usersetlookup' = 'no',
    'BATCHSIZE' = '1000'
  )
  MAX_BATCH_ROWS = 1000
  COMPRESSION = NONE
  AS 'https://REPLACE_WITH_GATEWAY_HOST/thales-gcp-crdp-protectbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION "thales-gcp-crdp-revealbulk-char" (b VARCHAR)
  RETURNS VARIANT
  RETURNS NULL ON NULL INPUT
  VOLATILE
  API_INTEGRATION = my_gcp_integration
  HEADERS = (
    'CRDPIP' = 'localhost',
    'CRDPPORT' = '8090',
    'mode' = 'revealbulk',
    'datatype' = 'char',
    'protection-profile' = 'char-internal',
    'keymetadatalocation' = 'internal',
    'showrevealinternalkey' = 'yes',
    'returnciphertextforuserwithnokeyaccess' = 'no',
    'usersetlookup' = 'no',
    'BATCHSIZE' = '1000'
  )
  MAX_BATCH_ROWS = 1000
  COMPRESSION = NONE
  CONTEXT_HEADERS = (CURRENT_USER)
  AS 'https://REPLACE_WITH_GATEWAY_HOST/thales-gcp-crdp-revealbulk-char';

-- Quoted names are case-sensitive; always call these with double quotes.
SELECT "thales-gcp-crdp-protectbulk-char"('ABCD1234') AS protected_value;
SELECT "thales-gcp-crdp-revealbulk-char"(
  "thales-gcp-crdp-protectbulk-char"('ABCD1234')::VARCHAR
) AS round_trip;
-- Grant USAGE on the integration to the role creating the functions as needed.
-- Grant USAGE on each function to appropriate caller roles; restrict reveal.


```

For external metadata, set `keymetadatalocation='external'` and the matching
`keymetadata` version, or use the two-argument definition in
`deploy/sql/snowflake-with-version.sql`. Do not mix internal/external policy modes.
The protect handler does not yet return external_version for storage.

Direct Cloud Shell protect smoke test after sidecar readiness (uses environment
fallbacks for settings not overridden here):

```bash
export RUN_URL="$(gcloud run services describe "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" --format='value(status.url)')"
curl --fail-with-body -i "$RUN_URL" \
  -H "Authorization: Bearer $(gcloud auth print-identity-token)" \
  -H 'Content-Type: application/json' \
  -H 'sf-custom-mode: protectbulk' \
  -H 'sf-custom-CRDPIP: localhost' \
  -H 'sf-custom-CRDPPORT: 8090' \
  --data-binary '{"data":[[0,"ABCD1234"]]}'
```

The Google identity needs invocation permission. For direct reveal testing,
also supply `sf-context-current-user` and actual ciphertext/metadata.

## 9. Later Java-only updates (already deployed sidecar)

Build/test/upload the new JAR as in section 1. Reinitialize variables if this is
a new Cloud Shell session. Do not run the sidecar conversion again.

```bash
cd ~
export PROJECT_ID='REPLACE_WITH_ACTUAL_PROJECT_ID'
export REGION='us-central1'
export SERVICE='thalesgcpsnowcrdpbulkfpe'
export DEPLOY_ID="$(date -u +%Y%m%d-%H%M%S)"
export JAVA_IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/snowflake-functions/crdp-bulk:java-update-${DEPLOY_ID}"
gcloud run services describe "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --format='yaml(spec.template.spec.containers.name,status.traffic)'
export JAVA_CONTAINER='java'
# Use the ACTUAL Java container name from the output above.
export PREVIOUS_REVISION="$(gcloud run services describe "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" --format='value(status.latestReadyRevisionName)')"
gcloud run services describe "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --format=export > "deploy/service.before-update-${DEPLOY_ID}.yaml"
sha256sum deploy/jar-container/function.jar
gcloud builds submit ./deploy/jar-container --project="$PROJECT_ID" --tag="$JAVA_IMAGE"
gcloud run services update "$SERVICE" --project="$PROJECT_ID" --region="$REGION" \
  --container="$JAVA_CONTAINER" --image="$JAVA_IMAGE"
```

This preserves CRDP, registration-secret configuration, Java ingress 8181, and
probes. Do not replace the service with a stale YAML that points Java back to
an earlier image. If traffic was pinned to an explicit older revision, inspect
status.traffic and deliberately route to the newly verified revision; do not
assume every deployment changes an existing pinned traffic assignment.

## 10. Focused diagnostics and rollback

```bash
gcloud logging read \
  "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${SERVICE}\" AND jsonPayload.message=\"CRDP connection target\"" \
  --project="$PROJECT_ID" --freshness=15m --limit=10 --format=json

gcloud run services describe "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --format='yaml(status.latestCreatedRevisionName,status.latestReadyRevisionName,status.traffic)'
export REVISION='REPLACE_WITH_REVISION_BEING_DIAGNOSED'
gcloud run revisions describe "$REVISION" --project="$PROJECT_ID" \
  --region="$REGION" --format='yaml(status.conditions)'
gcloud logging read \
  "resource.type=\"cloud_run_revision\" AND resource.labels.service_name=\"${SERVICE}\" AND resource.labels.revision_name=\"${REVISION}\"" \
  --project="$PROJECT_ID" --freshness=2h --order=asc --limit=200 --format=json
```

Expected connection target: `http://localhost:8090/v1/protectbulk` or revealbulk.
A missing CURRENT_USER or another validation failure may return before that log.
If /healthz returns 404 on 8090, use the separate CRDP health port 8080.
If Java reports address-in-use on 8080, move Java ingress/probe to 8181.

Rollback commands below are optional recovery actions, not routine deployment:

```bash
# Routes all traffic to the previously recorded revision.
# For a prior split, restore the saved traffic distribution instead.
gcloud run services update-traffic "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --to-revisions="${PREVIOUS_REVISION}=100"
# Only if the gateway config was changed and needs reverting:
gcloud api-gateway gateways update "$GATEWAY_ID" --api="$API_ID" \
  --api-config="$ACTIVE_CONFIG" --location="$GATEWAY_REGION" --project="$PROJECT_ID"
```

If reverting from a sidecar to the original remote-CRDP revision, restore the
matching SQL CRDPIP/CRDPPORT headers too. Keep exported service/config backups;
this procedure does not delete them or unrelated gateway configs.

## What was removed or corrected from the history

- Repeated variable declarations and diagnostic loops; variables are now grouped
  at session entry, with a fresh image/config identifier per run.
- The accidental RUN_SERVICE assignment to an HTTPS URL: IAM binding uses the
  service name, while backend address/audience use its HTTPS URL.
- The missing Maven invoker 1.3.2 reference: the current Dockerfile uses 1.3.1.
- Ad hoc file moves, repeated directory creation, and uploads to the wrong JAR path.
- Duplicate gateway creates and old intermediate application image tags.
- Failed health/ingress port combinations and unquoted YAML boolean values;
  the current preparation generator handles these correctly.
- Literal registration token export; replaced with a hidden interactive prompt.
- Shell history line numbers, pasted code fences as commands, incomplete logging
  commands, and the accidentally concatenated gcloud/export line.

The source history uses sample/redacted project/token values. None are treated
as authority for a new deployment; this file requires explicit real settings.

## References checked during reconciliation

- [Cloud Run containers/ports](https://docs.cloud.google.com/run/docs/configuring/services/containers)
- [Container-specific update flags](https://docs.cloud.google.com/sdk/gcloud/reference/run/services/update)
- [Snowflake external-function headers/context](https://docs.snowflake.com/en/sql-reference/sql/create-external-function)

API integration references: [CREATE](https://docs.snowflake.com/en/sql-reference/sql/create-api-integration), [ALTER](https://docs.snowflake.com/en/sql-reference/sql/alter-api-integration).
