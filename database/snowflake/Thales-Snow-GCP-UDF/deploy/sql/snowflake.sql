-- Select your database/schema and an appropriately privileged role first.
DESC API INTEGRATION my_gcp_integration;

-- Run the ALTER only after replacing EVERY placeholder and preserving ALL
-- current API_ALLOWED_PREFIXES from the live integration. SET replaces the list.
-- Keep the existing GOOGLE_AUDIENCE; this same value goes in gateway JWT config.
-- ALTER API INTEGRATION my_gcp_integration SET
--   API_ALLOWED_PREFIXES = (
--     'REPLACE_WITH_EXISTING_PREFIX_1',
--     'REPLACE_WITH_EVERY_OTHER_EXISTING_PREFIX',
--     'https://REPLACE_WITH_ACTUAL_GATEWAY_HOST/thales-gcp-crdp-protectbulk-char',
--     'https://REPLACE_WITH_ACTUAL_GATEWAY_HOST/thales-gcp-crdp-revealbulk-char'
--   );

CREATE OR REPLACE EXTERNAL FUNCTION "thales-gcp-crdp-protectbulk-char" (b VARCHAR)
  RETURNS VARIANT
  RETURNS NULL ON NULL INPUT
  VOLATILE
  API_INTEGRATION = my_gcp_integration
  HEADERS = (
    'CRDPIP' = 'REPLACE_WITH_REACHABLE_CRDP_HOST',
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
  AS 'https://your-companygateway.dev/thales-gcp-crdp-protectbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION "thales-gcp-crdp-revealbulk-char" (b VARCHAR)
  RETURNS VARIANT
  RETURNS NULL ON NULL INPUT
  VOLATILE
  API_INTEGRATION = my_gcp_integration
  HEADERS = (
    'CRDPIP' = 'REPLACE_WITH_REACHABLE_CRDP_HOST',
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
  AS 'https://your-companygateway.dev/thales-gcp-crdp-revealbulk-char';

-- Quoted names are case-sensitive; always call these with double quotes.
SELECT "thales-gcp-crdp-protectbulk-char"('ABCD1234') AS protected_value;
SELECT "thales-gcp-crdp-revealbulk-char"(
  "thales-gcp-crdp-protectbulk-char"('ABCD1234')::VARCHAR
) AS round_trip;
-- Grant USAGE on the integration to the role creating the functions as needed.
-- Grant USAGE on each function to appropriate caller roles; restrict reveal.

