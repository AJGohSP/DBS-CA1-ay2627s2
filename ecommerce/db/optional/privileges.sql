-- Optional least-privilege configuration (not part of the default setup).
-- Run as postgres after restoring the completed INVOKER database into
-- dbs_ca1_privilege in a dedicated cluster where neither role exists.
-- Roles are cluster-wide. Do not run against the submission database.
-- Use psql with -v ON_ERROR_STOP=1. After success, set the app password
-- interactively with: \password dbs_ca1_app
-- For the application, use dbs_ca1_app instead of postgres.
-- Preserve owners and ACLs when backing up this hardened database.
-- Neither the default database nor its routine-only export is hardened.

BEGIN;

DO $$
BEGIN
    IF CURRENT_DATABASE() <> 'dbs_ca1_privilege'
    THEN
        RAISE EXCEPTION 'Privilege pilot database required.';
    END IF;
END;
$$;

CREATE ROLE dbs_ca1_app WITH
    LOGIN
    NOINHERIT
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION
    NOBYPASSRLS;

CREATE ROLE dbs_ca1_routine_owner WITH
    NOLOGIN
    NOINHERIT
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION
    NOBYPASSRLS;

REVOKE CONNECT ON DATABASE dbs_ca1_privilege FROM PUBLIC;

GRANT CONNECT ON DATABASE dbs_ca1_privilege
    TO dbs_ca1_app;

GRANT USAGE ON SCHEMA public
    TO dbs_ca1_app, dbs_ca1_routine_owner;

-- Existing login.
GRANT SELECT (id, username, email, password, role, gender)
    ON public.member TO dbs_ca1_app;

-- Existing registration.
GRANT INSERT (username, email, dob, password, role, gender)
    ON public.member TO dbs_ca1_app;

GRANT USAGE ON SEQUENCE public.member_id_seq
    TO dbs_ca1_app;

-- Existing catalogue and product review retrieval.
GRANT SELECT ON
    public.member_role,
    public.product,
    public.review
TO dbs_ca1_app;

-- Permissions required by the routines.
GRANT SELECT (id, username, dob, role, gender)
    ON public.member TO dbs_ca1_routine_owner;

GRANT SELECT ON public.member_role
    TO dbs_ca1_routine_owner;

GRANT SELECT (id, name, unit_price, product_type)
    ON public.product TO dbs_ca1_routine_owner;

GRANT SELECT ON
    public.sale_order,
    public.sale_order_item
TO dbs_ca1_routine_owner;

GRANT SELECT, INSERT, UPDATE, DELETE ON
    public.review,
    public.comment
TO dbs_ca1_routine_owner;

-- Execute routines using the restricted owner and trusted search path.
ALTER ROUTINE public.create_review(INTEGER, INTEGER, NUMERIC, TEXT)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

ALTER ROUTINE public.update_review(INTEGER, INTEGER, NUMERIC, TEXT)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

ALTER ROUTINE public.delete_review(INTEGER, INTEGER)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

ALTER ROUTINE public.get_reviews(INTEGER)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

ALTER ROUTINE public.create_comment(INTEGER, INTEGER, TEXT, INTEGER)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

ALTER ROUTINE public.delete_comment(INTEGER, INTEGER)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

ALTER ROUTINE public.get_comments(INTEGER, INTEGER)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

ALTER ROUTINE public.get_sale_order_summary(
    INTEGER, DATE, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
)
    SECURITY DEFINER SET search_path TO pg_catalog, pg_temp;

-- Transfer ownership to the non-login role.
ALTER ROUTINE public.create_review(INTEGER, INTEGER, NUMERIC, TEXT)
    OWNER TO dbs_ca1_routine_owner;

ALTER ROUTINE public.update_review(INTEGER, INTEGER, NUMERIC, TEXT)
    OWNER TO dbs_ca1_routine_owner;

ALTER ROUTINE public.delete_review(INTEGER, INTEGER)
    OWNER TO dbs_ca1_routine_owner;

ALTER ROUTINE public.get_reviews(INTEGER)
    OWNER TO dbs_ca1_routine_owner;

ALTER ROUTINE public.create_comment(INTEGER, INTEGER, TEXT, INTEGER)
    OWNER TO dbs_ca1_routine_owner;

ALTER ROUTINE public.delete_comment(INTEGER, INTEGER)
    OWNER TO dbs_ca1_routine_owner;

ALTER ROUTINE public.get_comments(INTEGER, INTEGER)
    OWNER TO dbs_ca1_routine_owner;

ALTER ROUTINE public.get_sale_order_summary(
    INTEGER, DATE, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
)
    OWNER TO dbs_ca1_routine_owner;

-- Limit routine execution to the application role and routine owner.
REVOKE EXECUTE ON ROUTINE
    public.create_review(INTEGER, INTEGER, NUMERIC, TEXT),
    public.update_review(INTEGER, INTEGER, NUMERIC, TEXT),
    public.delete_review(INTEGER, INTEGER),
    public.get_reviews(INTEGER),
    public.create_comment(INTEGER, INTEGER, TEXT, INTEGER),
    public.delete_comment(INTEGER, INTEGER),
    public.get_comments(INTEGER, INTEGER),
    public.get_sale_order_summary(
        INTEGER, DATE, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
    )
FROM PUBLIC;

GRANT EXECUTE ON ROUTINE
    public.create_review(INTEGER, INTEGER, NUMERIC, TEXT),
    public.update_review(INTEGER, INTEGER, NUMERIC, TEXT),
    public.delete_review(INTEGER, INTEGER),
    public.get_reviews(INTEGER),
    public.create_comment(INTEGER, INTEGER, TEXT, INTEGER),
    public.delete_comment(INTEGER, INTEGER),
    public.get_comments(INTEGER, INTEGER),
    public.get_sale_order_summary(
        INTEGER, DATE, DATE, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT
    )
TO dbs_ca1_app;

COMMIT;
