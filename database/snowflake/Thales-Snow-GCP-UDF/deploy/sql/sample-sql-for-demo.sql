Sample SQL for demo

CREATE TABLE plaintext (
    custid SMALLINT NOT NULL,
    name VARCHAR,
    address VARCHAR,
    city VARCHAR,
    state VARCHAR,
    zip VARCHAR,
    phone VARCHAR,
    email VARCHAR,
    dob TIMESTAMP(6),
    creditcard BIGINT,
    creditcardcode VARCHAR,
    ssn VARCHAR,
    CONSTRAINT pk_custid PRIMARY KEY (custid)
);

CREATE TABLE plaintext_protected_internal (
    custid SMALLINT NOT NULL,
    name VARCHAR,
    address VARCHAR,
    city VARCHAR,
    state VARCHAR,
    zip VARCHAR,
    phone VARCHAR,
    email VARCHAR,
    dob TIMESTAMP(6),
    creditcard BIGINT,
    creditcardcode VARCHAR,
    ssn VARCHAR,
    CONSTRAINT pk_custid_int PRIMARY KEY (custid)
);


CREATE TABLE plaintext_protected_external (
    custid SMALLINT NOT NULL,
    name VARCHAR,
    address VARCHAR,
    address_header VARCHAR default '1001000',
    city VARCHAR,
    state VARCHAR,
    zip VARCHAR,
    phone VARCHAR,
    email VARCHAR,
    email_header VARCHAR default '1001000',
    dob TIMESTAMP(6),
    creditcard BIGINT,
    creditcard_header VARCHAR default '1002000',
    creditcardcode VARCHAR,
    creditcardcode_header VARCHAR default '1002000',
    ssn VARCHAR,
    ssn_header VARCHAR default '1001000',
    CONSTRAINT pk_custid_ext PRIMARY KEY (custid)
);

//Views
create or replace view customer_original_vw as select * from plaintext 

CREATE or replace view customer_internal_vw as select
    custid,
    name ,
    sf_tuts.gcp.thales_gcp_crdp_internal_revealbulk_char(address)::varchar as address ,
    city ,
    state ,
    zip ,
    phone ,
    sf_tuts.gcp.thales_gcp_crdp_internal_revealbulk_char(email)::varchar as email,
    dob,
    sf_tuts.gcp.thales_gcp_crdp_internal_revealbulk_nbr(creditcard)::number as creditcard,
    sf_tuts.gcp.thales_gcp_crdp_internal_revealbulk_nbr(creditcardcode)::varchar as creditcardcode,
    sf_tuts.gcp.thales_gcp_crdp_internal_revealbulk_nbr(ssn)::varchar as ssn
from plaintext_protected_internal;

create or replace view customer_external_vw as 
select 
    custid ,
    name ,
    sf_tuts.public.thales_gcp_crdp_external_revealbulk_char_with_version(address ,address_header)::varchar as address ,
    city ,
    state ,
    zip ,
    phone ,
    sf_tuts.public.thales_gcp_crdp_external_revealbulk_char_with_version(email , email_header)::varchar as email,
    dob ,
    sf_tuts.public.thales_gcp_crdp_external_revealbulk_nbr_with_version(creditcard,creditcard_header)::number as creditcard,
    sf_tuts.public.thales_gcp_crdp_external_revealbulk_nbr_with_version(creditcardcode ,creditcardcode_header)::varchar as creditcardcode,
    sf_tuts.public.thales_gcp_crdp_external_revealbulk_nbr_with_version(ssn ,ssn_header)::varchar as ssn, from plaintext_protected_external;


