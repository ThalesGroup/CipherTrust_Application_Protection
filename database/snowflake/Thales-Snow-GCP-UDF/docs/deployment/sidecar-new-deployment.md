# Simple new deployment: Java + CRDP sidecar from the first revision

Use this path for a NEW Cloud Run service, API, and gateway. Both containers
are deployed together. There is no intermediate Java-only service, gateway
recovery, merging, or later conversion. Existing gateways are not modified.

Assumptions: an existing GCP project, a Snowflake API integration (reuse or create
as described in section 2),
a valid CRDP registration token/policy, and permission to build/deploy, create
service accounts, grant access, and act as the runtime/gateway service accounts.
The names below must be unused. For an existing deployment use the other guides.

Run sections in order. PowerShell is local; Bash is Cloud Shell; SQL is Snowflake.
Stop if a command fails. These are reviewed instructions, not cloud-executed tests.
No `.py` files or PyYAML are required: the two-container YAML is written directly.

## 1. Build locally and upload

From the repository root in Windows PowerShell:

```powershell
mvn clean package '-Dmaven.test.skip=true'
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
& ./deploy/tests/test-headers.ps1
if ($LASTEXITCODE -ne 0) { throw 'Smoke tests failed' }
Copy-Item target/CADP-SNOW-GCP-UDF-0.0.2-SNAPSHOT-jar-with-dependencies.jar deploy/jar-container/function.jar -Force
Get-FileHash deploy/jar-container/function.jar -Algorithm SHA256
```

Upload `deploy/jar-container/` to `~/deploy/jar-container/` in Cloud Shell,
including Dockerfile, function.jar, .dockerignore, and .gcloudignore. Use the
current Dockerfile with Java invoker **1.3.1**; CRDP **1.3.1** is a separate pin.

## 2. Set variables and build images (Cloud Shell Bash)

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



Run DESC API INTEGRATION for the integration selected above. Copy its
API_GCP_SERVICE_ACCOUNT email and GOOGLE_AUDIENCE into the variables below.
For the reused integration keep its audience unchanged. These identify Snowflake to the gateway, not the gateway to Cloud Run.

```bash
cd ~
export PROJECT_ID='REPLACE_WITH_PROJECT_ID'
export REGION='us-central1'
export SERVICE='thales-crdp-sidecar'
export API_ID='thales-crdp-sidecar-api'
export GATEWAY_ID='thales-crdp-sidecar-gw'
export REPOSITORY='thales-crdp-sidecar'
export KEY_MANAGER_HOST='REPLACE_WITH_CIPHERTRUST_MANAGER_HOST'
export SNOWFLAKE_SA='REPLACE_WITH_API_GCP_SERVICE_ACCOUNT_EMAIL'
export SNOWFLAKE_AUDIENCE='REPLACE_WITH_EXISTING_GOOGLE_AUDIENCE'
export RUNTIME_SA="crdp-sidecar-runtime@${PROJECT_ID}.iam.gserviceaccount.com"
export GATEWAY_SA="crdp-sidecar-gateway@${PROJECT_ID}.iam.gserviceaccount.com"
export JAVA_IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPOSITORY}/java:$(date -u +%Y%m%d-%H%M%S)"
export CRDP_IMAGE="${REGION}-docker.pkg.dev/${PROJECT_ID}/${REPOSITORY}/crdp:1.3.1"
mkdir -p deploy/new-sidecar

gcloud config set project "$PROJECT_ID"
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com secretmanager.googleapis.com \
  apigateway.googleapis.com servicemanagement.googleapis.com \
  servicecontrol.googleapis.com --project="$PROJECT_ID"

gcloud iam service-accounts create crdp-sidecar-runtime --project="$PROJECT_ID"
gcloud iam service-accounts create crdp-sidecar-gateway --project="$PROJECT_ID"
gcloud artifacts repositories create "$REPOSITORY" \
  --project="$PROJECT_ID" --repository-format=docker --location="$REGION"
sha256sum deploy/jar-container/function.jar
# Compare the hash with your local build.
gcloud builds submit ./deploy/jar-container --project="$PROJECT_ID" --tag="$JAVA_IMAGE"

gcloud auth configure-docker "${REGION}-docker.pkg.dev"
docker pull thalesciphertrust/ciphertrust-restful-data-protection:1.3.1
docker tag thalesciphertrust/ciphertrust-restful-data-protection:1.3.1 "$CRDP_IMAGE"
docker push "$CRDP_IMAGE"
```

The deployer needs permission to act as the new service accounts. Resolve any
organization-specific IAM/build prerequisites before proceeding. The CRDP pin
matches the proven example; it is not a claim that 1.3.1 is the newest version.

## 3. Store the registration token

```bash
read -rsp 'CRDP registration token: ' CRDP_REG_TOKEN
printf '\n'
printf '%s' "$CRDP_REG_TOKEN" | gcloud secrets create crdp-sidecar-registration-token \
  --project="$PROJECT_ID" --replication-policy=automatic --data-file=-
unset CRDP_REG_TOKEN

gcloud secrets add-iam-policy-binding crdp-sidecar-registration-token \
  --project="$PROJECT_ID" --member="serviceAccount:$RUNTIME_SA" \
  --role=roles/secretmanager.secretAccessor
```

This creates a NEW secret with version 1. The token must allow the intended
registration/restart behavior. Manager must be reachable over HTTPS from Cloud Run.

## 4. Deploy both containers together

The unquoted EOF expands the Bash variables into the file. YAML values such as
'yes', 'no', '1000', and annotation values must remain quoted.

```bash
cat > deploy/new-sidecar/service.yaml <<EOF
apiVersion: serving.knative.dev/v1
kind: Service
metadata:
  name: ${SERVICE}
  annotations:
    run.googleapis.com/ingress: all
spec:
  template:
    metadata:
      annotations:
        run.googleapis.com/container-dependencies: '{"java":["crdp"]}'
        run.googleapis.com/cpu-throttling: 'false'
        autoscaling.knative.dev/minScale: '1'
        autoscaling.knative.dev/maxScale: '2'
    spec:
      serviceAccountName: ${RUNTIME_SA}
      containerConcurrency: 1
      timeoutSeconds: 120
      containers:
      - name: java
        image: ${JAVA_IMAGE}
        ports:
        - containerPort: 8181
        resources:
          limits:
            cpu: '1'
            memory: 512Mi
        env:
        - name: CRDPIP
          value: localhost
        - name: CRDPPORT
          value: '8090'
        - name: mode
          value: protectbulk
        - name: datatype
          value: char
        - name: protection_profile
          value: char-internal
        - name: keymetadatalocation
          value: internal
        - name: showrevealinternalkey
          value: 'yes'
        - name: returnciphertextforuserwithnokeyaccess
          value: 'no'
        - name: usersetlookup
          value: 'no'
        - name: BATCHSIZE
          value: '1000'
        startupProbe:
          tcpSocket:
            port: 8181
          timeoutSeconds: 2
          periodSeconds: 5
          failureThreshold: 48
      - name: crdp
        image: ${CRDP_IMAGE}
        resources:
          limits:
            cpu: '1'
            memory: 1Gi
        env:
        - name: KEY_MANAGER_HOST
          value: '${KEY_MANAGER_HOST}'
        - name: REGISTRATION_TOKEN
          valueFrom:
            secretKeyRef:
              name: crdp-sidecar-registration-token
              key: '1'
        - name: SERVER_MODE
          value: no-tls
        - name: CRDP_PORT
          value: '8090'
        startupProbe:
          httpGet:
            path: /healthz
            port: 8080
          timeoutSeconds: 2
          periodSeconds: 5
          failureThreshold: 48
  traffic:
  - latestRevision: true
    percent: 100
EOF

gcloud run services replace deploy/new-sidecar/service.yaml \
  --project="$PROJECT_ID" --region="$REGION"
export RUN_URL="$(gcloud run services describe "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" --format='value(status.url)')"
gcloud run services add-iam-policy-binding "$SERVICE" \
  --project="$PROJECT_ID" --region="$REGION" \
  --member="serviceAccount:$GATEWAY_SA" --role=roles/run.invoker
```

A new service requires IAM-authenticated invocation by default; no public
invocation grant is made here. Ingress permits the gateway to reach it.
Java uses 8181; CRDP API uses 8090; CRDP health uses 8080. CRDP must pass health
before Java starts. The policy `char-internal` must exist in your Manager, or
replace it consistently in the YAML and SQL. Minimum one instance with continuous
CPU incurs idle charges; the two containers scale together. Sizing is illustrative.

## 5. Create a new gateway with a complete spec

No existing OpenAPI file is read, merged, or overwritten.

```bash
cat > deploy/new-sidecar/openapi.yaml <<EOF
swagger: '2.0'
info:
  title: Thales CRDP sidecar
  version: '1.0.0'
schemes:
- https
produces:
- application/json
securityDefinitions:
  snowflake_crdp:
    type: oauth2
    flow: implicit
    authorizationUrl: ''
    x-google-issuer: '${SNOWFLAKE_SA}'
    x-google-jwks_uri: 'https://www.googleapis.com/robot/v1/metadata/x509/${SNOWFLAKE_SA}'
    x-google-audiences: '${SNOWFLAKE_AUDIENCE}'
paths:
  /protectbulk-char:
    post:
      operationId: protectBulkChar
      security:
      - snowflake_crdp: []
      x-google-backend:
        address: '${RUN_URL}'
        jwt_audience: '${RUN_URL}'
        path_translation: CONSTANT_ADDRESS
        deadline: 120.0
      responses:
        '200':
          description: Snowflake row results
  /revealbulk-char:
    post:
      operationId: revealBulkChar
      security:
      - snowflake_crdp: []
      x-google-backend:
        address: '${RUN_URL}'
        jwt_audience: '${RUN_URL}'
        path_translation: CONSTANT_ADDRESS
        deadline: 120.0
      responses:
        '200':
          description: Snowflake row results
EOF

gcloud api-gateway api-configs create initial-v1 --api="$API_ID" \
  --project="$PROJECT_ID" --openapi-spec=deploy/new-sidecar/openapi.yaml \
  --backend-auth-service-account="$GATEWAY_SA"
export MANAGED_SERVICE="$(gcloud api-gateway apis describe "$API_ID" \
  --project="$PROJECT_ID" --format='value(managedService)')"
gcloud services enable "$MANAGED_SERVICE" --project="$PROJECT_ID"
gcloud api-gateway gateways create "$GATEWAY_ID" --api="$API_ID" \
  --api-config=initial-v1 --location="$REGION" --project="$PROJECT_ID"
export GATEWAY_HOST="$(gcloud api-gateway gateways describe "$GATEWAY_ID" \
  --location="$REGION" --project="$PROJECT_ID" --format='value(defaultHostname)')"
printf 'New gateway: https://%s\n' "$GATEWAY_HOST"
```

Creating the config also creates the API if absent. Keep the two identity hops
separate: Snowflake JWT to gateway, gateway service identity to Cloud Run.

## 6. Allow the new gateway in Snowflake, then create SQL functions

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
    'https://YOUR_NEW_GATEWAY_HOST/protectbulk-char',
    'https://YOUR_NEW_GATEWAY_HOST/revealbulk-char'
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
    'https://YOUR_NEW_GATEWAY_HOST/protectbulk-char',
    'https://YOUR_NEW_GATEWAY_HOST/revealbulk-char'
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

Replace YOUR_NEW_GATEWAY_HOST in the SQL below with the hostname printed above.
Select your database/schema first. These new SQL names leave your previous
functions alone. Grant their USAGE to the intended roles; restrict reveal.

```sql
CREATE OR REPLACE EXTERNAL FUNCTION thales_crdp_sidecar_protect_char (b VARCHAR)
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
  AS 'https://YOUR_NEW_GATEWAY_HOST/protectbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION thales_crdp_sidecar_reveal_char (b VARCHAR)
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
  AS 'https://YOUR_NEW_GATEWAY_HOST/revealbulk-char';

-- Test protection and a round trip.
SELECT thales_crdp_sidecar_protect_char('ABCD1234') AS protected_value;
SELECT thales_crdp_sidecar_reveal_char(
  thales_crdp_sidecar_protect_char('ABCD1234')::VARCHAR
) AS round_trip;
-- Grant USAGE on the integration to the role creating the functions as needed.
-- Grant USAGE on each function to appropriate caller roles; restrict reveal.


```

The reveal context header is mandatory. CURRENT_USER is lowercased before CRDP
policy evaluation. For external metadata, use the actual external policy and
matching keymetadata/per-row version instead of this internal-metadata example.

## 7. Check startup and requests

```bash
gcloud run services logs read "$SERVICE" --project="$PROJECT_ID" \
  --region="$REGION" --freshness=30m --limit=100
```

Verify Java starts on 8181, CRDP health succeeds on 8080, and Java connection
logs show localhost:8090. Test SQL before increasing concurrency or batch limits.
The application's documented downstream-error and row-ID limitations still apply.

## Files needed

- Current function.jar and Dockerfile/build ignore files.
- This guide generates service.yaml and openapi.yaml in Cloud Shell.
- No gateway-additions fragment, recover-openapi.py, prepare-crdp-sidecar.py,
  test Python files, existing service export, or existing gateway spec is needed.

Checked locally for YAML structure and consistency; no GCP or Snowflake resources
were created while writing this guide. Keep the history-based consolidated guide
for existing deployments and troubleshooting.

References: [API configs](https://docs.cloud.google.com/api-gateway/docs/creating-api-config),
[Cloud Run sidecars](https://docs.cloud.google.com/run/docs/deploying#deploying_multiple_containers_to_a_service).

API integration references: [CREATE](https://docs.snowflake.com/en/sql-reference/sql/create-api-integration), [ALTER](https://docs.snowflake.com/en/sql-reference/sql/alter-api-integration).
