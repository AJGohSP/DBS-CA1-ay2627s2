BEGIN;

CREATE OR REPLACE FUNCTION public.get_sale_order_summary(
    p_actor_id INTEGER,
    p_start_date DATE DEFAULT NULL,
    p_end_date DATE DEFAULT NULL,
    p_status TEXT DEFAULT 'COMPLETED',
    p_product_type TEXT DEFAULT NULL,
    p_gender TEXT DEFAULT NULL,
    p_age_group TEXT DEFAULT NULL,
    p_group_by TEXT DEFAULT 'product',
    p_sort_by TEXT DEFAULT 'value',
    p_sort_direction TEXT DEFAULT 'desc'
)
RETURNS TABLE (
    rows JSONB,
    order_count BIGINT,
    member_count BIGINT,
    item_count BIGINT,
    total_quantity NUMERIC,
    total_value NUMERIC,
    total_completed_value NUMERIC,
    avg_value NUMERIC,
    unknown_member_order_count BIGINT,
    unknown_status_order_count BIGINT,
    invalid_item_count BIGINT,
    invalid_completed_item_count BIGINT,
    invalid_quantity_count BIGINT,
    empty_order_count BIGINT
)
LANGUAGE PLPGSQL
STABLE
SECURITY INVOKER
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

COMMIT;
