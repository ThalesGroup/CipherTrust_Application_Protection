
//New SCHEMAS
-- Create function schemas in sf_tuts
CREATE SCHEMA IF NOT EXISTS sf_tuts.gcp;
CREATE SCHEMA IF NOT EXISTS sf_tuts.aws;
CREATE SCHEMA IF NOT EXISTS sf_tuts.spcs;

-- Create data/workspace schemas in thalesdemo
CREATE SCHEMA IF NOT EXISTS thalesdemo.gcp;
CREATE SCHEMA IF NOT EXISTS thalesdemo.aws;
CREATE SCHEMA IF NOT EXISTS thalesdemo.spcs;

-- Database and Schema Usage
GRANT USAGE ON DATABASE sf_tuts TO ROLE ANALYST;
GRANT USAGE ON SCHEMA sf_tuts.gcp TO ROLE ANALYST;
GRANT USAGE ON SCHEMA sf_tuts.aws TO ROLE ANALYST;


CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_PROTECTBULK_CHAR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='protectbulk','usersetlookup'='no','keymetadatalocation'='external','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','keymetadata'='1001000','CRDPIP'='localhost','protection-profile'='char-external')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-protectbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_PROTECTBULK_NBR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='protectbulk','usersetlookup'='no','keymetadatalocation'='external','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','keymetadata'='1002000','CRDPIP'='localhost','protection-profile'='nbr-char-external')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-protectbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_REVEALBULK_CHAR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='revealbulk','usersetlookup'='no','keymetadatalocation'='external','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','keymetadata'='1001000','CRDPIP'='localhost','protection-profile'='char-external')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-revealbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_REVEALBULK_CHAR_WITH_VERSION("B" VARCHAR, "C" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='revealbulk','usersetlookup'='no','keymetadatalocation'='external','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','keymetadata'='1001000','CRDPIP'='localhost','protection-profile'='char-external')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-revealbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_REVEALBULK_NBR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='revealbulk','usersetlookup'='no','keymetadatalocation'='external','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','keymetadata'='1002000','CRDPIP'='localhost','protection-profile'='nbr-char-external')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-revealbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_EXTERNAL_REVEALBULK_NBR_WITH_VERSION("B" VARCHAR, "C" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='revealbulk','usersetlookup'='no','keymetadatalocation'='external','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','keymetadata'='1001000','CRDPIP'='localhost','protection-profile'='nbr-char-external')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-revealbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_INTERNAL_PROTECTBULK_CHAR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='protectbulk','usersetlookup'='no','keymetadatalocation'='internal','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','CRDPIP'='localhost','protection-profile'='char-internal')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-protectbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_INTERNAL_PROTECTBULK_NBR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='protectbulk','usersetlookup'='no','keymetadatalocation'='internal','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','CRDPIP'='localhost','protection-profile'='nbr-char-internal')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-protectbulk-char';


CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_INTERNAL_REVEALBULK_CHAR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='revealbulk','usersetlookup'='no','keymetadatalocation'='internal','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','CRDPIP'='localhost','protection-profile'='char-internal')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-revealbulk-char';

CREATE OR REPLACE EXTERNAL FUNCTION SF_TUTS.GCP.THALES_GCP_CRDP_INTERNAL_REVEALBULK_NBR("B" VARCHAR)
RETURNS VARIANT
STRICT
API_INTEGRATION = "MY_GCP_INTEGRATION"
HEADERS = ('mode'='revealbulk','usersetlookup'='no','keymetadatalocation'='internal','returnciphertextforuserwithnokeyaccess'='no','showrevealinternalkey'='yes','datatype'='char','BATCHSIZE'='1000','CRDPPORT'='8090','CRDPIP'='localhost','protection-profile'='nbr-char-internal')
CONTEXT_HEADERS = (CURRENT_USER)
MAX_BATCH_ROWS = 1000
COMPRESSION = NONE
AS 'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-revealbulk-char';

GRANT USAGE ON DATABASE thalesdemo TO ROLE analyst;
GRANT USAGE ON ALL SCHEMAS IN DATABASE thalesdemo TO ROLE analyst;
GRANT USAGE ON FUTURE SCHEMAS IN DATABASE thalesdemo TO ROLE analyst;

-- Step 2: Grant table creation and drop permissions at the schema level
GRANT CREATE TABLE ON ALL SCHEMAS IN DATABASE thalesdemo TO ROLE analyst;
GRANT CREATE TABLE ON FUTURE SCHEMAS IN DATABASE thalesdemo TO ROLE analyst;

-- Step 3: Grant DML permissions on existing tables
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN DATABASE thalesdemo TO ROLE analyst;

-- Step 4: Grant DML permissions on tables created in the future
GRANT SELECT, INSERT, UPDATE, DELETE ON FUTURE TABLES IN DATABASE thalesdemo TO ROLE analyst;


GRANT USAGE ON DATABASE sf_tuts TO ROLE ANALYST;
GRANT USAGE ON ALL SCHEMAS IN DATABASE sf_tuts TO ROLE ANALYST;
GRANT USAGE ON FUTURE SCHEMAS IN DATABASE sf_tuts TO ROLE ANALYST;

GRANT USAGE ON FUNCTION sf_tuts.public.thales_gcp_crdp_internal_revealbulk_char(VARCHAR) TO ROLE ANALYST;
GRANT USAGE ON FUNCTION sf_tuts.public.thales_gcp_crdp_internal_revealbulk_nbr(VARCHAR) TO ROLE ANALYST;
GRANT USAGE ON FUNCTION sf_tuts.public.thales_gcp_crdp_external_revealbulk_char(VARCHAR) TO ROLE ANALYST;
GRANT USAGE ON FUNCTION sf_tuts.public.thales_gcp_crdp_external_revealbulk_char_with_version(VARCHAR,VARCHAR) TO ROLE ANALYST;
GRANT USAGE ON FUNCTION sf_tuts.public.thales_gcp_crdp_external_revealbulk_nbr(VARCHAR) TO ROLE ANALYST;
GRANT USAGE ON FUNCTION sf_tuts.public.thales_gcp_crdp_external_revealbulk_nbr_with_version(VARCHAR,VARCHAR) TO ROLE ANALYST;



//add crdp 
ALTER API INTEGRATION my_gcp_integration SET
  API_ALLOWED_PREFIXES = (
    'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-protectbulk-char',
    'https://dsdftrwsedtgffde.gateway.dev/thales-gcp-crdp-revealbulk-char'
  );
