--
-- PostgreSQL database dump
--

\restrict uIow0VfIlwES757rGIuguPmVeN9HjameLkgBrB2kvExMPn5qf24nlZiKK2dkeTH

-- Dumped from database version 18.3
-- Dumped by pg_dump version 18.3

-- Started on 2027-01-02 18:33:32

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 248 (class 1255 OID 286875)
-- Name: create_comment(integer, integer, text, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.create_comment(IN p_actor_id integer, IN p_review_id integer, IN p_comment_text text, IN p_parent_comment_id integer, OUT comment_id integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_review_author_id INTEGER;
    v_parent public.comment%ROWTYPE;
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1 FROM public.member
        WHERE id = p_actor_id
    )
    THEN RAISE EXCEPTION 'Invalid member.' USING ERRCODE = 'P1003';
    END IF;

    IF p_review_id IS NULL OR p_review_id <= 0
    THEN RAISE EXCEPTION 'Invalid review ID.' USING ERRCODE = 'P1001';
    END IF;

    IF p_parent_comment_id IS NOT NULL AND p_parent_comment_id <= 0
    THEN RAISE EXCEPTION 'Invalid parent comment ID.' USING ERRCODE = 'P1001';
    END IF;

    IF p_comment_text IS NULL OR p_comment_text !~ '[^[:space:]]'
    THEN RAISE EXCEPTION 'Comment text cannot be blank.' USING ERRCODE = 'P1001';
    END IF;

    SELECT member_id
    INTO v_review_author_id
    FROM public.review
    WHERE id = p_review_id
    FOR UPDATE;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P1002';
    END IF;

    IF p_parent_comment_id IS NULL
    THEN
        IF p_actor_id = v_review_author_id
        THEN RAISE EXCEPTION 'You cannot comment directly on your own review.' USING ERRCODE = 'P1003';
        END IF;
    ELSE
        SELECT *
        INTO v_parent
        FROM public.comment
        WHERE review_id = p_review_id
            AND id = p_parent_comment_id;

        IF NOT FOUND
        THEN RAISE EXCEPTION 'Parent comment not found on this review.' USING ERRCODE = 'P1002';
        END IF;

        IF v_parent.deleted_at IS NOT NULL
        THEN RAISE EXCEPTION 'This comment has been removed.' USING ERRCODE = 'P1004';
        END IF;

        IF p_actor_id = v_review_author_id AND p_actor_id = v_parent.member_id
        THEN RAISE EXCEPTION 'You can only reply to other members on your own review.' USING ERRCODE = 'P1003';
        END IF;
    END IF;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text, created_at)
    VALUES (p_review_id, p_actor_id, p_parent_comment_id, p_comment_text, CLOCK_TIMESTAMP())
    RETURNING id INTO comment_id;
END;
$$;


--
-- TOC entry 233 (class 1255 OID 286871)
-- Name: create_review(integer, integer, numeric, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.create_review(IN p_actor_id integer, IN p_product_id integer, IN p_rating numeric, IN p_review_text text, OUT review_id integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_now TIMESTAMPTZ;
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1 FROM public.member
        WHERE id = p_actor_id
    )
    THEN RAISE EXCEPTION 'Invalid member.' USING ERRCODE = 'P1003';
    END IF;

    IF p_product_id IS NULL OR p_product_id <= 0
    THEN RAISE EXCEPTION 'Invalid product ID.' USING ERRCODE = 'P1001';
    END IF;

    IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 OR p_rating <> TRUNC(p_rating)
    THEN RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.' USING ERRCODE = 'P1001';
    END IF;

    IF p_review_text IS NULL OR p_review_text !~ '[^[:space:]]'
    THEN RAISE EXCEPTION 'Review text cannot be blank.' USING ERRCODE = 'P1001';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.product
        WHERE id = p_product_id
    )
    THEN RAISE EXCEPTION 'Product not found.' USING ERRCODE = 'P1002';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.sale_order AS so
        INNER JOIN public.sale_order_item AS soi ON soi.sale_order_id = so.id
        WHERE so.member_id = p_actor_id
            AND soi.product_id = p_product_id
            AND so.status = 'COMPLETED'
            AND soi.quantity > 0
            AND soi.quantity < 'Infinity'::NUMERIC
    )
    THEN RAISE EXCEPTION 'Only products from completed orders can be reviewed.' USING ERRCODE = 'P1005';
    END IF;

    v_now := CLOCK_TIMESTAMP();

    INSERT INTO public.review (member_id, product_id, rating, review_text, created_at, updated_at)
    VALUES (p_actor_id, p_product_id, p_rating::SMALLINT, p_review_text, v_now, v_now)
    ON CONFLICT ON CONSTRAINT review_member_product_uq DO NOTHING
    RETURNING id INTO review_id;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'You have already reviewed this product.' USING ERRCODE = 'P1004';
    END IF;
END;
$$;


--
-- TOC entry 249 (class 1255 OID 286876)
-- Name: delete_comment(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.delete_comment(IN p_actor_id integer, IN p_comment_id integer, OUT deleted_comment_id integer, OUT deletion_outcome text)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_review_id INTEGER;
    v_comment public.comment%ROWTYPE;
    v_parent_id INTEGER;
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1 FROM public.member
        WHERE id = p_actor_id
    )
    THEN RAISE EXCEPTION 'Invalid member.' USING ERRCODE = 'P1003';
    END IF;

    IF p_comment_id IS NULL OR p_comment_id <= 0
    THEN RAISE EXCEPTION 'Invalid comment ID.' USING ERRCODE = 'P1001';
    END IF;

    -- Resolve the containing review without locking the comment.
    SELECT review_id
    INTO v_review_id
    FROM public.comment
    WHERE id = p_comment_id;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'Comment not found.' USING ERRCODE = 'P1002';
    END IF;

    -- All comment mutations lock the review first.
    PERFORM 1 FROM public.review
    WHERE id = v_review_id
    FOR UPDATE;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P1002';
    END IF;

    -- Re-read after acquiring the review lock.
    SELECT *
    INTO v_comment
    FROM public.comment
    WHERE review_id = v_review_id
        AND id = p_comment_id;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'Comment not found.' USING ERRCODE = 'P1002';
    END IF;

    IF v_comment.member_id <> p_actor_id
    THEN RAISE EXCEPTION 'You can only delete your own comments.' USING ERRCODE = 'P1003';
    END IF;

    IF v_comment.deleted_at IS NOT NULL
    THEN RAISE EXCEPTION 'This comment has been removed.' USING ERRCODE = 'P1004';
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.comment
        WHERE review_id = v_review_id
            AND parent_comment_id = p_comment_id
    )
    THEN
        UPDATE public.comment
        SET comment_text = NULL,
            deleted_at = GREATEST(CLOCK_TIMESTAMP(), v_comment.created_at)
        WHERE id = p_comment_id;

        deleted_comment_id := p_comment_id;
        deletion_outcome := 'tombstoned';
    ELSE
        DELETE FROM public.comment
        WHERE id = p_comment_id
        RETURNING id INTO deleted_comment_id;

        deletion_outcome := 'deleted';
        v_parent_id := v_comment.parent_comment_id;

        -- Remove only tombstones which no longer have children.
        WHILE v_parent_id IS NOT NULL LOOP
            DELETE FROM public.comment AS c
            WHERE c.review_id = v_review_id
                AND c.id = v_parent_id
                AND c.deleted_at IS NOT NULL
                AND NOT EXISTS (
                    SELECT 1 FROM public.comment AS child
                    WHERE child.review_id = v_review_id
                        AND child.parent_comment_id = c.id
                )
            RETURNING c.parent_comment_id INTO v_parent_id;

            EXIT WHEN NOT FOUND;
        END LOOP;
    END IF;
END;
$$;


--
-- TOC entry 246 (class 1255 OID 286873)
-- Name: delete_review(integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.delete_review(IN p_actor_id integer, IN p_review_id integer, OUT deleted_review_id integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_member_id INTEGER;
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1 FROM public.member
        WHERE id = p_actor_id
    )
    THEN RAISE EXCEPTION 'Invalid member.' USING ERRCODE = 'P1003';
    END IF;

    IF p_review_id IS NULL OR p_review_id <= 0
    THEN RAISE EXCEPTION 'Invalid review ID.' USING ERRCODE = 'P1001';
    END IF;

    SELECT member_id
    INTO v_member_id
    FROM public.review
    WHERE id = p_review_id
    FOR UPDATE;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P1002';
    END IF;

    IF v_member_id <> p_actor_id
    THEN RAISE EXCEPTION 'You can only delete your own reviews.' USING ERRCODE = 'P1003';
    END IF;

    DELETE FROM public.review
    WHERE id = p_review_id
    RETURNING id INTO deleted_review_id;
END;
$$;


--
-- TOC entry 250 (class 1255 OID 286877)
-- Name: get_comments(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_comments(p_actor_id integer, p_review_id integer) RETURNS TABLE(id integer, review_id integer, parent_comment_id integer, member_id integer, username character varying, comment_text text, created_at timestamp with time zone, is_deleted boolean, can_reply boolean, can_delete boolean, depth integer, display_order bigint)
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_review_author_id INTEGER;
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1 FROM public.member AS m
        WHERE m.id = p_actor_id
    )
    THEN RAISE EXCEPTION 'Invalid member.' USING ERRCODE = 'P1003';
    END IF;

    IF p_review_id IS NULL OR p_review_id <= 0
    THEN RAISE EXCEPTION 'Invalid review ID.' USING ERRCODE = 'P1001';
    END IF;

    SELECT r.member_id
    INTO v_review_author_id
    FROM public.review AS r
    WHERE r.id = p_review_id;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P1002';
    END IF;

    RETURN QUERY
    WITH RECURSIVE thread AS (
        SELECT
            c.id,
            c.review_id,
            c.parent_comment_id,
            c.member_id,
            c.comment_text,
            c.created_at,
            c.deleted_at,
            0 AS depth
        FROM public.comment AS c
        WHERE c.review_id = p_review_id
            AND c.parent_comment_id IS NULL

        UNION ALL

        SELECT
            c.id,
            c.review_id,
            c.parent_comment_id,
            c.member_id,
            c.comment_text,
            c.created_at,
            c.deleted_at,
            t.depth + 1
        FROM public.comment AS c
        INNER JOIN thread AS t ON c.review_id = t.review_id
            AND c.parent_comment_id = t.id
    )
    SEARCH DEPTH FIRST BY created_at, id SET traversal_path
    SELECT
        t.id,
        t.review_id,
        t.parent_comment_id,
        CASE WHEN t.deleted_at IS NULL THEN t.member_id END,
        CASE WHEN t.deleted_at IS NULL THEN m.username END,
        CASE WHEN t.deleted_at IS NULL THEN t.comment_text END,
        t.created_at,
        t.deleted_at IS NOT NULL AS is_deleted,
        t.deleted_at IS NULL AND (p_actor_id <> v_review_author_id OR p_actor_id <> t.member_id) AS can_reply,
        t.deleted_at IS NULL AND p_actor_id = t.member_id AS can_delete,
        t.depth,
        ROW_NUMBER() OVER (ORDER BY t.traversal_path) AS display_order
    FROM thread AS t
    INNER JOIN public.member AS m ON m.id = t.member_id
    ORDER BY t.traversal_path;
END;
$$;


--
-- TOC entry 247 (class 1255 OID 286874)
-- Name: get_reviews(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_reviews(p_actor_id integer) RETURNS TABLE(id integer, product_id integer, product_name character varying, rating smallint, review_text text, created_at timestamp with time zone, updated_at timestamp with time zone)
    LANGUAGE plpgsql STABLE
    AS $$
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1 FROM public.member AS m
        WHERE m.id = p_actor_id
    )
    THEN RAISE EXCEPTION 'Invalid member.' USING ERRCODE = 'P1003';
    END IF;

    RETURN QUERY
    SELECT
        r.id,
        r.product_id,
        p.name,
        r.rating,
        r.review_text,
        r.created_at,
        r.updated_at
    FROM public.review AS r
    INNER JOIN public.product AS p ON p.id = r.product_id
    WHERE r.member_id = p_actor_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;


--
-- TOC entry 251 (class 1255 OID 286878)
-- Name: get_sale_order_summary(integer, date, date, text, text, text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_sale_order_summary(p_actor_id integer, p_start_date date DEFAULT NULL::date, p_end_date date DEFAULT NULL::date, p_status text DEFAULT 'COMPLETED'::text, p_product_type text DEFAULT NULL::text, p_gender text DEFAULT NULL::text, p_age_group text DEFAULT NULL::text, p_group_by text DEFAULT 'product'::text, p_sort_by text DEFAULT 'value'::text, p_sort_direction text DEFAULT 'desc'::text) RETURNS TABLE(rows jsonb, order_count bigint, member_count bigint, item_count bigint, total_quantity numeric, total_value numeric, total_completed_value numeric, avg_value numeric, unknown_member_order_count bigint, unknown_status_order_count bigint, invalid_item_count bigint, invalid_completed_item_count bigint, invalid_quantity_count bigint, empty_order_count bigint)
    LANGUAGE plpgsql STABLE
    AS $$
DECLARE
    v_start_at TIMESTAMP;
    v_end_before TIMESTAMP;
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1
        FROM public.member AS m
        INNER JOIN public.member_role AS mr ON mr.id = m.role
        WHERE m.id = p_actor_id
            AND mr.name = 'ADMIN'
    )
    THEN RAISE EXCEPTION 'Administrator access required.' USING ERRCODE = 'P1003';
    END IF;

    IF p_status IS NULL OR p_status NOT IN (
        'COMPLETED', 'PACKING', 'CANCELLED', 'ALL', 'UNKNOWN'
    )
    THEN RAISE EXCEPTION 'Invalid order status filter.' USING ERRCODE = 'P1001';
    END IF;

    IF p_gender IS NOT NULL AND p_gender NOT IN (
        'M', 'F', 'UNKNOWN'
    )
    THEN RAISE EXCEPTION 'Invalid gender filter.' USING ERRCODE = 'P1001';
    END IF;

    IF p_age_group IS NOT NULL AND p_age_group NOT IN (
        '0-17', '18-24', '25-34', '35-44', '45-54', '55-64', '65+', 'UNKNOWN'
    )
    THEN RAISE EXCEPTION 'Invalid age group filter.' USING ERRCODE = 'P1001';
    END IF;

    IF p_group_by IS NULL OR p_group_by NOT IN (
        'product', 'product_type', 'member', 'gender', 'age_group', 'month', 'year', 'status', 'items'
    )
    THEN RAISE EXCEPTION 'Invalid grouping.' USING ERRCODE = 'P1001';
    END IF;

    IF p_sort_by IS NULL OR p_sort_by NOT IN (
        'value', 'quantity', 'latest', 'orders', 'members', 'average', 'label'
    )
    THEN RAISE EXCEPTION 'Invalid sort metric.' USING ERRCODE = 'P1001';
    END IF;

    IF p_group_by = 'items' AND p_sort_by NOT IN (
        'value', 'quantity', 'latest'
    )
    THEN RAISE EXCEPTION 'Sort metric is not available for individual items.' USING ERRCODE = 'P1001';
    END IF;

    IF p_sort_direction IS NULL OR p_sort_direction NOT IN (
        'asc', 'desc'
    )
    THEN RAISE EXCEPTION 'Invalid sort direction.' USING ERRCODE = 'P1001';
    END IF;

    IF (p_start_date IS NOT NULL AND NOT ISFINITE(p_start_date))
        OR (p_end_date IS NOT NULL AND NOT ISFINITE(p_end_date))
        OR (p_start_date IS NOT NULL AND p_end_date IS NOT NULL AND p_start_date > p_end_date)
    THEN RAISE EXCEPTION 'Invalid date range.' USING ERRCODE = 'P1001';
    END IF;

    -- Convert inclusive calendar dates into a half-open timestamp range.
    BEGIN
        v_start_at := p_start_date::TIMESTAMP;
        v_end_before := p_end_date::TIMESTAMP + INTERVAL '1 day';
    EXCEPTION
        WHEN DATETIME_FIELD_OVERFLOW
        THEN RAISE EXCEPTION 'Date range exceeds the supported timestamp range.' USING ERRCODE = 'P1001';
    END;

    RETURN QUERY
    WITH orders_with_details AS (
        -- One row per order, with demographics as of the order date.
        SELECT
            so.id AS order_id,
            CASE WHEN ISFINITE(so.order_datetime) THEN so.order_datetime END AS datetime,
            CASE
                WHEN so.status IN ('COMPLETED', 'PACKING', 'CANCELLED') THEN so.status::TEXT
                ELSE 'UNKNOWN'
            END AS status,
            m.id AS member_id,
            m.username,
            CASE
                WHEN UPPER(m.gender::TEXT) IN ('M', 'F') THEN UPPER(m.gender::TEXT)
                ELSE 'UNKNOWN'
            END AS gender,
            CASE
                WHEN ISFINITE(so.order_datetime)
                    AND ISFINITE(m.dob)
                    AND m.dob <= so.order_datetime::DATE
                THEN EXTRACT(YEAR FROM AGE(so.order_datetime::DATE::TIMESTAMP, m.dob::TIMESTAMP))
            END AS age
        FROM public.sale_order AS so
        LEFT JOIN public.member AS m ON m.id = so.member_id
        WHERE (v_start_at IS NULL OR so.order_datetime >= v_start_at)
            AND (v_end_before IS NULL OR so.order_datetime < v_end_before)
            AND (
                (v_start_at IS NULL AND v_end_before IS NULL)
                    OR ISFINITE(so.order_datetime)
            )
    ),
    orders_with_age_group AS (
        SELECT
            h.*,
            CASE
                WHEN h.age IS NULL THEN 'UNKNOWN'
                WHEN h.age <= 17 THEN '0-17'
                WHEN h.age <= 24 THEN '18-24'
                WHEN h.age <= 34 THEN '25-34'
                WHEN h.age <= 44 THEN '35-44'
                WHEN h.age <= 54 THEN '45-54'
                WHEN h.age <= 64 THEN '55-64'
                ELSE '65+'
            END AS age_group
        FROM orders_with_details AS h
    ),
    filtered_orders AS (
        SELECT h.*
        FROM orders_with_age_group AS h
        WHERE (p_status = 'ALL' OR h.status = p_status)
            AND (p_gender IS NULL OR h.gender = p_gender)
            AND (p_age_group IS NULL OR h.age_group = p_age_group)
    ),
    empty_order_summary AS (
        -- Empty order headers cannot match a product category.
        SELECT COUNT(*) AS empty_order_count
        FROM (
            SELECT h.order_id
            FROM filtered_orders AS h

            EXCEPT

            SELECT soi.sale_order_id
            FROM public.sale_order_item AS soi
        ) AS empty_orders
    ),
    filtered_items AS (
        -- One row per matching order item, not one row per order.
        SELECT
            h.order_id,
            h.datetime,
            h.status,
            h.member_id,
            h.username,
            h.gender,
            h.age_group,
            soi.id AS item_id,
            soi.quantity,
            p.id AS product_id,
            p.name,
            p.unit_price AS price,
            CASE WHEN p.product_type ~ '[^[:space:]]' THEN p.product_type::TEXT END AS type,
            (soi.quantity > 0 AND soi.quantity < 'Infinity'::NUMERIC) IS TRUE AS quantity_is_valid,
            (p.unit_price >= 0 AND p.unit_price < 'Infinity'::NUMERIC) IS TRUE AS price_is_valid
        FROM filtered_orders AS h
        INNER JOIN public.sale_order_item AS soi ON soi.sale_order_id = h.order_id
        INNER JOIN public.product AS p ON p.id = soi.product_id
        WHERE p_product_type IS NULL OR (
            p.product_type ~ '[^[:space:]]' AND p.product_type = p_product_type
        )
    ),
    items_with_values AS (
        SELECT
            l.*,
            CASE
                WHEN l.quantity_is_valid AND l.price_is_valid THEN l.quantity * l.price
            END AS value,
            (l.quantity_is_valid AND l.price_is_valid) AS value_is_valid
        FROM filtered_items AS l
    ),
    items_with_group_key AS (
        -- One stable group key and display label; items need neither.
        SELECT
            l.*,
            CASE p_group_by
                WHEN 'product' THEN l.product_id::TEXT
                WHEN 'product_type' THEN l.type
                WHEN 'member' THEN l.member_id::TEXT
                WHEN 'gender' THEN l.gender
                WHEN 'age_group' THEN l.age_group
                WHEN 'month' THEN
                    TO_CHAR(l.datetime, 'YYYY-MM') ||
                    CASE WHEN EXTRACT(YEAR FROM l.datetime) < 0 THEN ' BC' ELSE '' END
                WHEN 'year' THEN
                    TO_CHAR(l.datetime, 'YYYY') ||
                    CASE WHEN EXTRACT(YEAR FROM l.datetime) < 0 THEN ' BC' ELSE '' END
                WHEN 'status' THEN l.status
            END AS group_key
        FROM items_with_values AS l
    ),
    items_with_group_label AS (
        SELECT
            l.*,
            CASE p_group_by
                WHEN 'product' THEN COALESCE(l.name, 'Unknown')
                WHEN 'member' THEN COALESCE(l.username, 'Unknown')
                WHEN 'gender' THEN CASE WHEN l.gender = 'UNKNOWN' THEN 'Unknown' ELSE l.gender END
                WHEN 'age_group' THEN CASE WHEN l.age_group = 'UNKNOWN' THEN 'Unknown' ELSE l.age_group END
                WHEN 'status' THEN CASE WHEN l.status = 'UNKNOWN' THEN 'Unknown' ELSE l.status END
                WHEN 'product_type' THEN COALESCE(l.group_key, 'Unknown (missing category)')
                WHEN 'month' THEN COALESCE(l.group_key, 'Unknown date')
                WHEN 'year' THEN COALESCE(l.group_key, 'Unknown date')
            END AS group_label
        FROM items_with_group_key AS l
    ),
    raw_aggregates AS (
        -- The empty grouping set computes global distinct counts independently.
        SELECT
            GROUPING(l.group_key, l.group_label) AS grouping_mask,
            l.group_key,
            l.group_label,
            COUNT(DISTINCT l.order_id) AS order_count,
            COUNT(DISTINCT l.member_id) AS member_count,
            COUNT(*) AS item_count,
            SUM(l.quantity) FILTER (WHERE l.quantity_is_valid) AS quantity,
            SUM(l.value) AS value,
            SUM(l.value) FILTER (WHERE l.status = 'COMPLETED') AS completed_value,
            MAX(l.datetime) AS latest_datetime,
            COUNT(DISTINCT l.order_id) FILTER (WHERE l.member_id IS NULL) AS unknown_member_order_count,
            COUNT(DISTINCT l.order_id) FILTER (WHERE l.status = 'UNKNOWN') AS unknown_status_order_count,
            COUNT(*) FILTER (WHERE NOT l.value_is_valid) AS invalid_item_count,
            COUNT(*) FILTER (WHERE NOT l.value_is_valid AND l.status = 'COMPLETED') AS invalid_completed_item_count,
            COUNT(*) FILTER (WHERE NOT l.quantity_is_valid) AS invalid_quantity_count
        FROM items_with_group_label AS l
        GROUP BY GROUPING SETS ((l.group_key, l.group_label), ())
        HAVING GROUPING(l.group_key, l.group_label) = 3 OR p_group_by <> 'items'
    ),
    validated_metrics AS (
        -- A partial sum is not a valid complete total.
        SELECT
            a.grouping_mask,
            a.group_key,
            a.group_label,
            a.order_count,
            a.member_count,
            a.item_count,
            CASE WHEN a.invalid_quantity_count = 0 THEN COALESCE(a.quantity, 0) END AS total_quantity,
            CASE WHEN a.invalid_item_count = 0 THEN COALESCE(a.value, 0) END AS total_value,
            CASE
                WHEN a.invalid_completed_item_count = 0 THEN COALESCE(a.completed_value, 0)
            END AS total_completed_value,
            a.latest_datetime,
            a.unknown_member_order_count,
            a.unknown_status_order_count,
            a.invalid_item_count,
            a.invalid_completed_item_count,
            a.invalid_quantity_count
        FROM raw_aggregates AS a
    ),
    final_metrics AS (
        SELECT
            v.*,
            v.total_value / NULLIF(v.order_count, 0) AS avg_value
        FROM validated_metrics AS v
    ),
    display_rows AS (
        -- Present groups and detail items through a common sorting structure.
        SELECT
            m.group_key AS tie_group_key,
            NULL::INTEGER AS tie_item_id,
            m.total_value AS sort_value,
            m.total_quantity AS sort_quantity,
            m.latest_datetime AS sort_datetime,
            m.order_count AS sort_orders,
            m.member_count AS sort_members,
            m.avg_value AS sort_avg_value,
            m.group_label AS sort_label,
            JSONB_BUILD_OBJECT(
                'group_key', m.group_key,
                'group_label', m.group_label,
                'order_count', m.order_count::TEXT,
                'member_count', m.member_count::TEXT,
                'item_count', m.item_count::TEXT,
                'total_quantity', m.total_quantity::TEXT,
                'total_value', m.total_value::TEXT,
                'total_completed_value', m.total_completed_value::TEXT,
                'avg_value', m.avg_value::TEXT,
                'latest_datetime', m.latest_datetime,
                'unknown_member_order_count', m.unknown_member_order_count::TEXT,
                'unknown_status_order_count', m.unknown_status_order_count::TEXT,
                'invalid_item_count', m.invalid_item_count::TEXT,
                'invalid_completed_item_count', m.invalid_completed_item_count::TEXT,
                'invalid_quantity_count', m.invalid_quantity_count::TEXT
            ) AS raw_data
        FROM final_metrics AS m
        WHERE m.grouping_mask = 0

        UNION ALL

        SELECT
            NULL::TEXT,
            l.item_id,
            l.value,
            CASE WHEN l.quantity_is_valid THEN l.quantity END,
            l.datetime,
            NULL::BIGINT,
            NULL::BIGINT,
            NULL::NUMERIC,
            NULL::TEXT,
            JSONB_BUILD_OBJECT(
                'item_id', l.item_id,
                'order_id', l.order_id,
                'datetime', l.datetime,
                'member_id', l.member_id,
                'username', l.username,
                'gender', l.gender,
                'age_group', l.age_group,
                'product_id', l.product_id,
                'name', l.name,
                'type', l.type,
                'quantity', l.quantity::TEXT,
                'price', l.price::TEXT,
                'quantity_is_valid', l.quantity_is_valid,
                'price_is_valid', l.price_is_valid,
                'value', l.value::TEXT,
                'value_is_valid', l.value_is_valid,
                'status', l.status
            )
        FROM items_with_values AS l
        WHERE p_group_by = 'items'
    ),
    sortable_rows AS (
        SELECT
            r.*,
            CASE p_sort_by
                WHEN 'value' THEN r.sort_value
                WHEN 'quantity' THEN r.sort_quantity
                WHEN 'orders' THEN r.sort_orders
                WHEN 'members' THEN r.sort_members
                WHEN 'average' THEN r.sort_avg_value
            END AS numeric_key,
            CASE WHEN p_sort_by = 'latest' THEN r.sort_datetime END AS datetime_key,
            CASE WHEN p_sort_by = 'label' THEN r.sort_label END AS text_key
        FROM display_rows AS r
    ),
    ordered_json_rows AS (
        -- ORDER BY inside the aggregate guarantees the JSON array order.
        SELECT COALESCE(
            JSONB_AGG(
                r.raw_data ORDER BY
                    CASE WHEN p_sort_direction = 'asc' THEN r.numeric_key END ASC NULLS LAST,
                    CASE WHEN p_sort_direction = 'desc' THEN r.numeric_key END DESC NULLS LAST,
                    CASE WHEN p_sort_direction = 'asc' THEN r.datetime_key END ASC NULLS LAST,
                    CASE WHEN p_sort_direction = 'desc' THEN r.datetime_key END DESC NULLS LAST,
                    CASE WHEN p_sort_direction = 'asc' THEN r.text_key END ASC NULLS LAST,
                    CASE WHEN p_sort_direction = 'desc' THEN r.text_key END DESC NULLS LAST,
                    r.tie_group_key COLLATE "C" ASC NULLS LAST,
                    r.tie_item_id ASC NULLS LAST
            ),
            '[]'::JSONB
        ) AS rows
        FROM sortable_rows AS r
    )
    SELECT
        p.rows,
        m.order_count,
        m.member_count,
        m.item_count,
        m.total_quantity,
        m.total_value,
        m.total_completed_value,
        m.avg_value,
        m.unknown_member_order_count,
        m.unknown_status_order_count,
        m.invalid_item_count,
        m.invalid_completed_item_count,
        m.invalid_quantity_count,
        h.empty_order_count
    FROM final_metrics AS m
    CROSS JOIN empty_order_summary AS h
    CROSS JOIN ordered_json_rows AS p
    WHERE m.grouping_mask = 3;
END;
$$;


--
-- TOC entry 245 (class 1255 OID 286872)
-- Name: update_review(integer, integer, numeric, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.update_review(IN p_actor_id integer, IN p_review_id integer, IN p_rating numeric, IN p_review_text text, OUT updated_review_id integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_review public.review%ROWTYPE;
BEGIN
    IF p_actor_id IS NULL OR p_actor_id <= 0 OR NOT EXISTS (
        SELECT 1 FROM public.member
        WHERE id = p_actor_id
    )
    THEN RAISE EXCEPTION 'Invalid member.' USING ERRCODE = 'P1003';
    END IF;

    IF p_review_id IS NULL OR p_review_id <= 0
    THEN RAISE EXCEPTION 'Invalid review ID.' USING ERRCODE = 'P1001';
    END IF;

    IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 OR p_rating <> TRUNC(p_rating)
    THEN RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.' USING ERRCODE = 'P1001';
    END IF;

    IF p_review_text IS NULL OR p_review_text !~ '[^[:space:]]'
    THEN RAISE EXCEPTION 'Review text cannot be blank.' USING ERRCODE = 'P1001';
    END IF;

    SELECT *
    INTO v_review
    FROM public.review
    WHERE id = p_review_id
    FOR UPDATE;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'Review not found.' USING ERRCODE = 'P1002';
    END IF;

    IF v_review.member_id <> p_actor_id
    THEN RAISE EXCEPTION 'You can only update your own reviews.' USING ERRCODE = 'P1003';
    END IF;

    IF v_review.rating = p_rating AND v_review.review_text = p_review_text
    THEN
        updated_review_id := v_review.id;
        RETURN;
    END IF;

    UPDATE public.review
    SET rating = p_rating::SMALLINT,
        review_text = p_review_text,
        updated_at = GREATEST(CLOCK_TIMESTAMP(), v_review.updated_at)
    WHERE id = p_review_id
    RETURNING id INTO updated_review_id;
END;
$$;


--
-- TOC entry 232 (class 1259 OID 286837)
-- Name: comment; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.comment (
    id integer NOT NULL,
    review_id integer NOT NULL,
    member_id integer NOT NULL,
    parent_comment_id integer,
    comment_text text,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT comment_content_ck CHECK ((((deleted_at IS NULL) AND (comment_text IS NOT NULL) AND (comment_text ~ '[^[:space:]]'::text)) OR ((deleted_at IS NOT NULL) AND (comment_text IS NULL)))),
    CONSTRAINT comment_not_self_ck CHECK (((parent_comment_id IS NULL) OR (parent_comment_id <> id))),
    CONSTRAINT comment_time_ck CHECK ((isfinite(created_at) AND ((deleted_at IS NULL) OR (isfinite(deleted_at) AND (deleted_at >= created_at)))))
);


--
-- TOC entry 231 (class 1259 OID 286836)
-- Name: comment_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.comment ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.comment_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 219 (class 1259 OID 286722)
-- Name: member; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.member (
    id integer NOT NULL,
    username character varying(50) NOT NULL,
    email character varying(50) NOT NULL,
    dob date NOT NULL,
    password character varying(255) NOT NULL,
    role integer NOT NULL,
    gender character(1) NOT NULL
);


--
-- TOC entry 220 (class 1259 OID 286732)
-- Name: member_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.member_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5095 (class 0 OID 0)
-- Dependencies: 220
-- Name: member_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.member_id_seq OWNED BY public.member.id;


--
-- TOC entry 221 (class 1259 OID 286733)
-- Name: member_role; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.member_role (
    id integer NOT NULL,
    name character varying(25)
);


--
-- TOC entry 222 (class 1259 OID 286737)
-- Name: member_role_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.member_role_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5096 (class 0 OID 0)
-- Dependencies: 222
-- Name: member_role_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.member_role_id_seq OWNED BY public.member_role.id;


--
-- TOC entry 223 (class 1259 OID 286738)
-- Name: product; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.product (
    id integer NOT NULL,
    name character varying(255),
    description text,
    unit_price numeric NOT NULL,
    stock_quantity numeric DEFAULT 0 NOT NULL,
    country character varying(100),
    product_type character varying(50),
    image_url character varying(255) DEFAULT '/images/product.png'::character varying,
    manufactured_on timestamp without time zone
);


--
-- TOC entry 224 (class 1259 OID 286748)
-- Name: product_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.product_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5097 (class 0 OID 0)
-- Dependencies: 224
-- Name: product_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.product_id_seq OWNED BY public.product.id;


--
-- TOC entry 230 (class 1259 OID 286805)
-- Name: review; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.review (
    id integer NOT NULL,
    member_id integer NOT NULL,
    product_id integer NOT NULL,
    rating smallint NOT NULL,
    review_text text NOT NULL,
    created_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    updated_at timestamp with time zone DEFAULT CURRENT_TIMESTAMP NOT NULL,
    CONSTRAINT review_rating_ck CHECK (((rating >= 1) AND (rating <= 5))),
    CONSTRAINT review_text_ck CHECK ((review_text ~ '[^[:space:]]'::text)),
    CONSTRAINT review_time_ck CHECK ((isfinite(created_at) AND isfinite(updated_at) AND (updated_at >= created_at)))
);


--
-- TOC entry 229 (class 1259 OID 286804)
-- Name: review_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.review ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.review_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 225 (class 1259 OID 286749)
-- Name: sale_order; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sale_order (
    id integer NOT NULL,
    member_id integer,
    order_datetime timestamp without time zone NOT NULL,
    status character varying(10)
);


--
-- TOC entry 226 (class 1259 OID 286754)
-- Name: sale_order_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sale_order_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5098 (class 0 OID 0)
-- Dependencies: 226
-- Name: sale_order_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sale_order_id_seq OWNED BY public.sale_order.id;


--
-- TOC entry 227 (class 1259 OID 286755)
-- Name: sale_order_item; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sale_order_item (
    id integer NOT NULL,
    sale_order_id integer NOT NULL,
    product_id integer NOT NULL,
    quantity numeric NOT NULL
);


--
-- TOC entry 228 (class 1259 OID 286764)
-- Name: sale_order_item_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sale_order_item_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5099 (class 0 OID 0)
-- Dependencies: 228
-- Name: sale_order_item_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sale_order_item_id_seq OWNED BY public.sale_order_item.id;


--
-- TOC entry 4894 (class 2604 OID 286765)
-- Name: member id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member ALTER COLUMN id SET DEFAULT nextval('public.member_id_seq'::regclass);


--
-- TOC entry 4895 (class 2604 OID 286766)
-- Name: member_role id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_role ALTER COLUMN id SET DEFAULT nextval('public.member_role_id_seq'::regclass);


--
-- TOC entry 4896 (class 2604 OID 286767)
-- Name: product id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product ALTER COLUMN id SET DEFAULT nextval('public.product_id_seq'::regclass);


--
-- TOC entry 4899 (class 2604 OID 286768)
-- Name: sale_order id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order ALTER COLUMN id SET DEFAULT nextval('public.sale_order_id_seq'::regclass);


--
-- TOC entry 4900 (class 2604 OID 286769)
-- Name: sale_order_item id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item ALTER COLUMN id SET DEFAULT nextval('public.sale_order_item_id_seq'::regclass);


--
-- TOC entry 4930 (class 2606 OID 286851)
-- Name: comment comment_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT comment_pkey PRIMARY KEY (id);


--
-- TOC entry 4932 (class 2606 OID 286853)
-- Name: comment comment_review_id_uq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT comment_review_id_uq UNIQUE (review_id, id);


--
-- TOC entry 4911 (class 2606 OID 286771)
-- Name: member member_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_email_key UNIQUE (email);


--
-- TOC entry 4913 (class 2606 OID 286773)
-- Name: member member_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_pkey PRIMARY KEY (id);


--
-- TOC entry 4917 (class 2606 OID 286775)
-- Name: member_role member_role_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_role
    ADD CONSTRAINT member_role_pkey PRIMARY KEY (id);


--
-- TOC entry 4915 (class 2606 OID 286777)
-- Name: member member_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_username_key UNIQUE (username);


--
-- TOC entry 4919 (class 2606 OID 286779)
-- Name: product product_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product
    ADD CONSTRAINT product_pkey PRIMARY KEY (id);


--
-- TOC entry 4925 (class 2606 OID 286825)
-- Name: review review_member_product_uq; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT review_member_product_uq UNIQUE (member_id, product_id);


--
-- TOC entry 4927 (class 2606 OID 286823)
-- Name: review review_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT review_pkey PRIMARY KEY (id);


--
-- TOC entry 4923 (class 2606 OID 286781)
-- Name: sale_order_item sale_order_item_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT sale_order_item_pkey PRIMARY KEY (id);


--
-- TOC entry 4921 (class 2606 OID 286783)
-- Name: sale_order sale_order_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order
    ADD CONSTRAINT sale_order_pkey PRIMARY KEY (id);


--
-- TOC entry 4933 (class 1259 OID 286870)
-- Name: comment_review_parent_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX comment_review_parent_created_idx ON public.comment USING btree (review_id, parent_comment_id, created_at, id);


--
-- TOC entry 4928 (class 1259 OID 286869)
-- Name: review_product_updated_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX review_product_updated_idx ON public.review USING btree (product_id, updated_at DESC, id DESC);


--
-- TOC entry 4940 (class 2606 OID 286859)
-- Name: comment comment_member_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT comment_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.member(id) ON DELETE RESTRICT;


--
-- TOC entry 4941 (class 2606 OID 286864)
-- Name: comment comment_parent_fk; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT comment_parent_fk FOREIGN KEY (review_id, parent_comment_id) REFERENCES public.comment(review_id, id);


--
-- TOC entry 4942 (class 2606 OID 286854)
-- Name: comment comment_review_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT comment_review_id_fkey FOREIGN KEY (review_id) REFERENCES public.review(id) ON DELETE CASCADE;


--
-- TOC entry 4934 (class 2606 OID 286784)
-- Name: member fk_member_role_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT fk_member_role_id FOREIGN KEY (role) REFERENCES public.member_role(id);


--
-- TOC entry 4936 (class 2606 OID 286789)
-- Name: sale_order_item fk_sale_order_item_product; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT fk_sale_order_item_product FOREIGN KEY (product_id) REFERENCES public.product(id);


--
-- TOC entry 4937 (class 2606 OID 286794)
-- Name: sale_order_item fk_sale_order_item_sale_order; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT fk_sale_order_item_sale_order FOREIGN KEY (sale_order_id) REFERENCES public.sale_order(id);


--
-- TOC entry 4935 (class 2606 OID 286799)
-- Name: sale_order fk_sale_order_member; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order
    ADD CONSTRAINT fk_sale_order_member FOREIGN KEY (member_id) REFERENCES public.member(id);


--
-- TOC entry 4938 (class 2606 OID 286826)
-- Name: review review_member_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT review_member_id_fkey FOREIGN KEY (member_id) REFERENCES public.member(id) ON DELETE RESTRICT;


--
-- TOC entry 4939 (class 2606 OID 286831)
-- Name: review review_product_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT review_product_id_fkey FOREIGN KEY (product_id) REFERENCES public.product(id) ON DELETE RESTRICT;


-- Completed on 2027-01-02 18:33:32

--
-- PostgreSQL database dump complete
--

\unrestrict uIow0VfIlwES757rGIuguPmVeN9HjameLkgBrB2kvExMPn5qf24nlZiKK2dkeTH

