BEGIN;

DO $$
DECLARE
    v_summary RECORD;
    v_group_by TEXT;
    v_expected_groups INTEGER;
    v_expected_ids INTEGER[];
    v_sort_by TEXT;
    v_expected_key TEXT;
BEGIN
    -- Reconcile the untouched backup's default completed scope.
    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1);

    IF v_summary.order_count IS DISTINCT FROM 23
        OR v_summary.member_count IS DISTINCT FROM 13
        OR v_summary.item_count IS DISTINCT FROM 46
        OR v_summary.total_quantity IS DISTINCT FROM 76
        OR v_summary.total_value IS DISTINCT FROM 2499.40
        OR v_summary.total_completed_value IS DISTINCT FROM 2499.40
        OR ROUND(v_summary.avg_value, 2) IS DISTINCT FROM 108.67
        OR v_summary.empty_order_count IS DISTINCT FROM 2
        OR v_summary.invalid_item_count IS DISTINCT FROM 0
        OR v_summary.invalid_completed_item_count IS DISTINCT FROM 0
        OR (v_summary.rows -> 0 ->> 'invalid_completed_item_count')::BIGINT IS DISTINCT FROM 0
        OR v_summary.invalid_quantity_count IS DISTINCT FROM 0
        OR v_summary.unknown_member_order_count IS DISTINCT FROM 0
        OR v_summary.unknown_status_order_count IS DISTINCT FROM 0
        OR JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 20
    THEN RAISE EXCEPTION 'FAIL: Default completed reconciliation';
    END IF;

    RAISE NOTICE 'PASS: Default completed reconciliation';

    -- Group order counts must not be summed into the global order count.
    IF (
        SELECT SUM((j.raw_data ->> 'order_count')::BIGINT)
        FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
    ) IS DISTINCT FROM 46
        OR (
            SELECT SUM((j.raw_data ->> 'total_value')::NUMERIC)
            FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
        ) IS DISTINCT FROM 2499.40
    THEN RAISE EXCEPTION 'FAIL: Group/global aggregation';
    END IF;

    RAISE NOTICE 'PASS: Group/global aggregation';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_status => 'ALL', p_group_by => 'status');

    IF v_summary.order_count IS DISTINCT FROM 28
        OR v_summary.member_count IS DISTINCT FROM 13
        OR v_summary.item_count IS DISTINCT FROM 51
        OR v_summary.total_quantity IS DISTINCT FROM 82
        OR v_summary.total_value IS DISTINCT FROM 2653.80
        OR v_summary.total_completed_value IS DISTINCT FROM 2499.40
        OR ROUND(v_summary.avg_value, 2) IS DISTINCT FROM 94.78
        OR v_summary.empty_order_count IS DISTINCT FROM 3
        OR JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 3
        OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = 'PACKING'
                AND (j.raw_data ->> 'order_count')::BIGINT = 3
                AND (j.raw_data ->> 'total_value')::NUMERIC = 116.60
                AND (j.raw_data ->> 'total_completed_value')::NUMERIC = 0
        ) OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = 'CANCELLED'
                AND (j.raw_data ->> 'order_count')::BIGINT = 2
                AND (j.raw_data ->> 'total_value')::NUMERIC = 37.80
        )
    THEN RAISE EXCEPTION 'FAIL: All-status reconciliation';
    END IF;

    RAISE NOTICE 'PASS: All-status reconciliation';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_status => 'PACKING');

    IF v_summary.order_count IS DISTINCT FROM 3
        OR v_summary.total_value IS DISTINCT FROM 116.60
        OR v_summary.total_completed_value IS DISTINCT FROM 0
        OR v_summary.empty_order_count IS DISTINCT FROM 1
    THEN RAISE EXCEPTION 'FAIL: Packing scope';
    END IF;

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_status => 'CANCELLED');

    IF v_summary.order_count IS DISTINCT FROM 2
        OR v_summary.total_value IS DISTINCT FROM 37.80
        OR v_summary.total_completed_value IS DISTINCT FROM 0
        OR v_summary.empty_order_count IS DISTINCT FROM 0
    THEN RAISE EXCEPTION 'FAIL: Cancelled scope';
    END IF;

    RAISE NOTICE 'PASS: Packing and cancelled scopes';

    -- Every dimension preserves independent totals and additive reconciliation.
    FOR v_group_by, v_expected_groups IN
        SELECT *
        FROM (VALUES
            ('product', 20),
            ('product_type', 13),
            ('member', 13),
            ('gender', 2),
            ('age_group', 3),
            ('month', 4),
            ('year', 1),
            ('status', 1)
        ) AS expected(dimension, group_count)
    LOOP
        SELECT * INTO STRICT v_summary
        FROM public.get_sale_order_summary(1, p_group_by => v_group_by);

        IF JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM v_expected_groups
            OR v_summary.order_count IS DISTINCT FROM 23
            OR v_summary.member_count IS DISTINCT FROM 13
            OR (
                SELECT SUM((j.raw_data ->> 'item_count')::BIGINT)
                FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            ) IS DISTINCT FROM 46
            OR (
                SELECT SUM((j.raw_data ->> 'total_value')::NUMERIC)
                FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            ) IS DISTINCT FROM 2499.40
            OR (
                SELECT SUM((j.raw_data ->> 'total_quantity')::NUMERIC)
                FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            ) IS DISTINCT FROM 76
        THEN RAISE EXCEPTION 'FAIL: Grouping %', v_group_by;
        END IF;

        RAISE NOTICE 'PASS: Grouping %', v_group_by;
    END LOOP;

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_group_by => 'year');

    IF v_summary.rows -> 0 ->> 'group_key' IS DISTINCT FROM '2025'
        OR v_summary.rows -> 0 ->> 'group_label' IS DISTINCT FROM '2025'
        OR (v_summary.rows -> 0 ->> 'total_value')::NUMERIC IS DISTINCT FROM 2499.40
    THEN RAISE EXCEPTION 'FAIL: Annual key and label';
    END IF;

    RAISE NOTICE 'PASS: Annual key and label';

    -- Detail rows must match an independently sorted query for both directions.
    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, p_status => 'ALL', p_group_by => 'items', p_sort_direction => 'asc'
    );

    SELECT ARRAY_AGG(soi.id ORDER BY soi.quantity * p.unit_price ASC, soi.id)
    INTO v_expected_ids
    FROM public.sale_order_item AS soi
    INNER JOIN public.product AS p ON p.id = soi.product_id;

    IF v_summary.order_count IS DISTINCT FROM 28
        OR v_summary.total_value IS DISTINCT FROM 2653.80
        OR JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 51
        OR (
            SELECT ARRAY_AGG((j.raw_data ->> 'item_id')::INTEGER ORDER BY j.ordinality)
            FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) WITH ORDINALITY AS j(raw_data, ordinality)
        ) IS DISTINCT FROM v_expected_ids
    THEN RAISE EXCEPTION 'FAIL: Item ascending order';
    END IF;

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_status => 'ALL', p_group_by => 'items');

    SELECT ARRAY_AGG(soi.id ORDER BY soi.quantity * p.unit_price DESC, soi.id)
    INTO v_expected_ids
    FROM public.sale_order_item AS soi
    INNER JOIN public.product AS p ON p.id = soi.product_id;

    IF (
        SELECT ARRAY_AGG((j.raw_data ->> 'item_id')::INTEGER ORDER BY j.ordinality)
        FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) WITH ORDINALITY AS j(raw_data, ordinality)
    ) IS DISTINCT FROM v_expected_ids
    THEN RAISE EXCEPTION 'FAIL: Item descending order';
    END IF;

    RAISE NOTICE 'PASS: Item grain, sort directions and ID ties';

    -- Combined date, category, gender, age and status filters.
    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2025-01-01', DATE '2025-03-31', 'COMPLETED',
        'Insulated Bottle', 'M', '25-34', 'product', 'quantity', 'desc'
    );

    IF v_summary.order_count IS DISTINCT FROM 4
        OR v_summary.member_count IS DISTINCT FROM 4
        OR v_summary.item_count IS DISTINCT FROM 5
        OR v_summary.total_quantity IS DISTINCT FROM 8
        OR v_summary.total_value IS DISTINCT FROM 279.20
        OR JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 4
        OR (v_summary.rows -> 0 ->> 'group_key') IS DISTINCT FROM '11'
    THEN RAISE EXCEPTION 'FAIL: Combined filters and group sorting';
    END IF;

    RAISE NOTICE 'PASS: Combined filters and group sorting';

    -- Each remaining group sort selector uses its own typed metric.
    FOR v_sort_by, v_expected_key IN
        SELECT *
        FROM (VALUES
            ('orders', '1'),
            ('members', '1'),
            ('average', '15'),
            ('latest', '11'),
            ('label', '6')
        ) AS expected(metric, first_key)
    LOOP
        SELECT * INTO STRICT v_summary
        FROM public.get_sale_order_summary(1, p_sort_by => v_sort_by);

        IF v_summary.rows -> 0 ->> 'group_key' IS DISTINCT FROM v_expected_key
        THEN RAISE EXCEPTION 'FAIL: Sort metric %', v_sort_by;
        END IF;

        RAISE NOTICE 'PASS: Sort metric %', v_sort_by;
    END LOOP;

    -- The end date includes orders later that day.
    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, DATE '2025-01-05', DATE '2025-01-05');

    IF v_summary.order_count IS DISTINCT FROM 1
        OR v_summary.item_count IS DISTINCT FROM 2
        OR v_summary.total_value IS DISTINCT FROM 76.70
    THEN RAISE EXCEPTION 'FAIL: Inclusive date';
    END IF;

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_end_date => DATE '2025-01-05');

    IF v_summary.total_value IS DISTINCT FROM 76.70
    THEN RAISE EXCEPTION 'FAIL: End-only date';
    END IF;

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_start_date => DATE '2025-04-25');

    IF v_summary.order_count IS DISTINCT FROM 0
        OR v_summary.empty_order_count IS DISTINCT FROM 2
    THEN RAISE EXCEPTION 'FAIL: Start-only date';
    END IF;

    RAISE NOTICE 'PASS: Inclusive and one-sided date bounds';

    -- Empty headers and no matching lines are different grain.
    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2025-04-25', DATE '2025-04-28',
        p_product_type => 'No matching category'
    );

    IF v_summary.order_count IS DISTINCT FROM 0
        OR v_summary.member_count IS DISTINCT FROM 0
        OR v_summary.item_count IS DISTINCT FROM 0
        OR v_summary.total_quantity IS DISTINCT FROM 0
        OR v_summary.total_value IS DISTINCT FROM 0
        OR v_summary.total_completed_value IS DISTINCT FROM 0
        OR v_summary.avg_value IS NOT NULL
        OR v_summary.empty_order_count IS DISTINCT FROM 2
        OR v_summary.rows IS DISTINCT FROM '[]'::JSONB
    THEN RAISE EXCEPTION 'FAIL: Empty line scope';
    END IF;

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, p_product_type => 'No matching category', p_group_by => 'items'
    );

    IF v_summary.order_count IS DISTINCT FROM 0
        OR v_summary.total_value IS DISTINCT FROM 0
        OR v_summary.avg_value IS NOT NULL
        OR v_summary.rows IS DISTINCT FROM '[]'::JSONB
    THEN RAISE EXCEPTION 'FAIL: Empty item scope';
    END IF;

    RAISE NOTICE 'PASS: Empty line scope and pre-category empty headers';

    -- Administrator authorization and selector validation
    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(2);

        RAISE EXCEPTION 'FAIL: Non-admin authorized';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Non-admin rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(NULL);

        RAISE EXCEPTION 'FAIL: Missing actor authorized';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Missing actor rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_status => NULL);

        RAISE EXCEPTION 'FAIL: Missing required status accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Missing required status rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_status => 'INVALID');

        RAISE EXCEPTION 'FAIL: Invalid status accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Invalid status rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_gender => 'INVALID');

        RAISE EXCEPTION 'FAIL: Invalid gender accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Invalid gender rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_age_group => 'INVALID');

        RAISE EXCEPTION 'FAIL: Invalid age group accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Invalid age group rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_group_by => 'INVALID');

        RAISE EXCEPTION 'FAIL: Invalid grouping accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Invalid grouping rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_sort_by => 'INVALID');

        RAISE EXCEPTION 'FAIL: Invalid sort metric accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Invalid sort metric rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_group_by => 'items', p_sort_by => 'orders');

        RAISE EXCEPTION 'FAIL: Incompatible item sort accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Incompatible item sort rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_sort_direction => 'INVALID');

        RAISE EXCEPTION 'FAIL: Invalid sort direction accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Invalid sort direction rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, DATE '2025-03-01', DATE '2025-01-01');

        RAISE EXCEPTION 'FAIL: Reversed dates accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Reversed dates rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_end_date => 'infinity'::DATE);

        RAISE EXCEPTION 'FAIL: Nonfinite date accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Nonfinite date rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_start_date => DATE '500000-01-01');

        RAISE EXCEPTION 'FAIL: Out-of-range timestamp accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Out-of-range timestamp rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_sale_order_summary(1, p_end_date => DATE '294276-12-31');

        RAISE EXCEPTION 'FAIL: Out-of-range exclusive end accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Out-of-range exclusive end rejected';
    END;

    -- Controlled quality fixtures, separate from the original 2025 orders.
    -- Explicit fixture IDs do not consume the original serial sequences.
    INSERT INTO public.member (id, username, email, dob, password, role, gender)
    VALUES
        (10001, 'fixture18', 'fixture18@example.invalid', '2012-06-15', 'test only', 2, 'M'),
        (10002, 'fixture17', 'fixture17@example.invalid', '2012-06-16', 'test only', 2, 'F'),
        (10003, 'fixturefuture', 'fixturefuture@example.invalid', '2040-01-01', 'test only', 2, 'X'),
        (10004, 'fixtureinfinite', 'fixtureinfinite@example.invalid', 'infinity', 'test only', 2, 'F');

    INSERT INTO public.product (id, name, unit_price, product_type)
    VALUES
        (10001, 'Fixture normal', 10, 'Fixture normal'),
        (10002, 'Fixture free', 0, NULL),
        (10003, 'Fixture negative price', -5, 'Fixture invalid price'),
        (10004, 'Fixture infinite price', 'Infinity'::NUMERIC, 'Fixture invalid price'),
        (10005, 'Fixture NaN price', 'NaN'::NUMERIC, 'Fixture invalid price'),
        (10006, 'Fixture actual Unknown type', 8, 'Unknown'),
        (10007, 'Fixture blank type', 4, '   '),
        (10008, 'Fixture undated', 5, 'Fixture undated'),
        (10009, 'Fixture precise', 0.12345678901234567890, 'Fixture precise');

    INSERT INTO public.sale_order (id, member_id, order_datetime, status)
    VALUES
        (10001, 10001, '2030-06-15 10:00:00', 'COMPLETED'),
        (10002, 10002, '2030-06-15 11:00:00', 'PACKING'),
        (10003, NULL, '2030-06-15 12:00:00', NULL),
        (10004, 10003, '2030-06-15 13:00:00', 'COMPLETED'),
        (10005, 10004, '2030-06-15 14:00:00', 'COMPLETED'),
        (10006, 10001, '2030-06-15 15:00:00', 'COMPLETED'),
        (10007, 10001, '2030-06-16 10:00:00', 'COMPLETED'),
        (10008, 10001, '2030-06-17 10:00:00', 'COMPLETED'),
        (10009, 10002, '2030-06-17 11:00:00', 'PACKING'),
        (10010, 10001, 'infinity', 'COMPLETED'),
        (10011, 10001, '-infinity', 'COMPLETED'),
        (10012, 10001, '2030-06-18 10:00:00', 'COMPLETED');

    INSERT INTO public.sale_order_item (id, sale_order_id, product_id, quantity)
    VALUES
        (10001, 10001, 10001, 1.5),
        (10002, 10001, 10002, 2),
        (10003, 10002, 10006, 1),
        (10004, 10003, 10007, 1),
        (10005, 10004, 10001, 1),
        (10006, 10005, 10001, 1),
        (10007, 10007, 10001, 2),
        (10008, 10007, 10001, 0),
        (10009, 10007, 10001, -1),
        (10010, 10007, 10001, 'NaN'::NUMERIC),
        (10011, 10007, 10001, 'Infinity'::NUMERIC),
        (10012, 10007, 10001, '-Infinity'::NUMERIC),
        (10013, 10008, 10001, 2),
        (10014, 10009, 10001, 1),
        (10015, 10009, 10003, 1),
        (10016, 10009, 10004, 1),
        (10017, 10009, 10005, 1),
        (10018, 10010, 10008, 1),
        (10019, 10011, 10008, 1),
        (10020, 10012, 10009, 1);

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2030-06-15', DATE '2030-06-15', 'ALL', p_group_by => 'product_type'
    );

    IF v_summary.order_count IS DISTINCT FROM 5
        OR v_summary.member_count IS DISTINCT FROM 4
        OR v_summary.item_count IS DISTINCT FROM 6
        OR v_summary.total_quantity IS DISTINCT FROM 7.5
        OR v_summary.total_value IS DISTINCT FROM 47
        OR v_summary.total_completed_value IS DISTINCT FROM 35
        OR v_summary.avg_value IS DISTINCT FROM 9.4
        OR v_summary.empty_order_count IS DISTINCT FROM 1
        OR v_summary.unknown_member_order_count IS DISTINCT FROM 1
        OR v_summary.unknown_status_order_count IS DISTINCT FROM 1
        OR v_summary.invalid_item_count IS DISTINCT FROM 0
        OR JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 3
        OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' IS NULL
                AND j.raw_data ->> 'group_label' = 'Unknown (missing category)'
                AND (j.raw_data ->> 'total_value')::NUMERIC = 4
                AND (j.raw_data ->> 'item_count')::BIGINT = 2
        ) OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = 'Unknown'
                AND (j.raw_data ->> 'total_value')::NUMERIC = 8
        )
    THEN RAISE EXCEPTION 'FAIL: Unknown buckets and valid amounts';
    END IF;

    RAISE NOTICE 'PASS: Unknown buckets, free price, fractional quantity and empty header';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2030-06-15', DATE '2030-06-15', 'ALL', p_group_by => 'age_group'
    );

    IF JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 3
        OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = '18-24'
                AND (j.raw_data ->> 'order_count')::BIGINT = 1
                AND (j.raw_data ->> 'total_value')::NUMERIC = 15
        ) OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = '0-17'
                AND (j.raw_data ->> 'total_value')::NUMERIC = 8
        ) OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = 'UNKNOWN'
                AND (j.raw_data ->> 'order_count')::BIGINT = 3
        )
    THEN RAISE EXCEPTION 'FAIL: Age boundaries and unknown ages';
    END IF;

    RAISE NOTICE 'PASS: Age boundaries, future and nonfinite DOB';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2030-06-15', DATE '2030-06-15', 'UNKNOWN',
        p_gender => 'UNKNOWN', p_age_group => 'UNKNOWN'
    );

    IF v_summary.order_count IS DISTINCT FROM 1
        OR v_summary.member_count IS DISTINCT FROM 0
        OR v_summary.total_value IS DISTINCT FROM 4
        OR v_summary.total_completed_value IS DISTINCT FROM 0
    THEN RAISE EXCEPTION 'FAIL: Combined unknown filters';
    END IF;

    RAISE NOTICE 'PASS: Combined unknown filters';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2030-06-16', DATE '2030-06-16', p_group_by => 'items',
        p_sort_by => 'quantity', p_sort_direction => 'asc'
    );

    IF v_summary.order_count IS DISTINCT FROM 1
        OR v_summary.item_count IS DISTINCT FROM 6
        OR v_summary.invalid_quantity_count IS DISTINCT FROM 5
        OR v_summary.invalid_item_count IS DISTINCT FROM 5
        OR v_summary.invalid_completed_item_count IS DISTINCT FROM 5
        OR v_summary.total_quantity IS NOT NULL
        OR v_summary.total_value IS NOT NULL
        OR v_summary.total_completed_value IS NOT NULL
        OR v_summary.avg_value IS NOT NULL
        OR (v_summary.rows -> 0 ->> 'item_id')::INTEGER IS DISTINCT FROM 10007
        OR (v_summary.rows -> -1 ->> 'value') IS NOT NULL
        OR (v_summary.rows -> 0 -> 'quantity_is_valid') IS DISTINCT FROM 'true'::JSONB
        OR (v_summary.rows -> -1 -> 'quantity_is_valid') IS DISTINCT FROM 'false'::JSONB
        OR (v_summary.rows -> -1 -> 'price_is_valid') IS DISTINCT FROM 'true'::JSONB
        OR (v_summary.rows -> -1 -> 'value_is_valid') IS DISTINCT FROM 'false'::JSONB
    THEN RAISE EXCEPTION 'FAIL: Invalid quantity and incomplete totals';
    END IF;

    RAISE NOTICE 'PASS: Invalid quantities, incomplete totals and NULLS LAST';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2030-06-16', DATE '2030-06-16', p_group_by => 'product'
    );

    IF JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 1
        OR (v_summary.rows -> 0 ->> 'invalid_completed_item_count')::BIGINT IS DISTINCT FROM 5
        OR v_summary.rows -> 0 ->> 'total_completed_value' IS NOT NULL
    THEN RAISE EXCEPTION 'FAIL: Grouped completed-item diagnostic';
    END IF;

    RAISE NOTICE 'PASS: Grouped completed-item diagnostic';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, DATE '2030-06-17', DATE '2030-06-17', 'ALL');

    IF v_summary.order_count IS DISTINCT FROM 2
        OR v_summary.item_count IS DISTINCT FROM 5
        OR v_summary.invalid_quantity_count IS DISTINCT FROM 0
        OR v_summary.invalid_item_count IS DISTINCT FROM 3
        OR v_summary.invalid_completed_item_count IS DISTINCT FROM 0
        OR v_summary.total_quantity IS DISTINCT FROM 6
        OR v_summary.total_value IS NOT NULL
        OR v_summary.avg_value IS NOT NULL
        OR v_summary.total_completed_value IS DISTINCT FROM 20
    THEN RAISE EXCEPTION 'FAIL: Invalid noncompleted price';
    END IF;

    RAISE NOTICE 'PASS: Invalid prices affect only relevant measures';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, p_product_type => 'Fixture undated', p_group_by => 'month'
    );

    IF v_summary.order_count IS DISTINCT FROM 2
        OR JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 1
        OR v_summary.rows -> 0 ->> 'group_key' IS NOT NULL
        OR v_summary.rows -> 0 ->> 'latest_datetime' IS NOT NULL
        OR v_summary.total_value IS DISTINCT FROM 10
    THEN RAISE EXCEPTION 'FAIL: Unknown timestamp grouping';
    END IF;

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, p_start_date => DATE '2030-01-01', p_product_type => 'Fixture undated'
    );

    IF v_summary.order_count IS DISTINCT FROM 0
        OR v_summary.rows IS DISTINCT FROM '[]'::JSONB
    THEN RAISE EXCEPTION 'FAIL: Nonfinite date filtered';
    END IF;

    RAISE NOTICE 'PASS: Nonfinite order dates';

    -- The original 2025 seed and 2030 fixtures must form distinct annual groups.
    -- Nonfinite timestamps form a separate unknown-date group.
    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(1, p_group_by => 'year');

    IF v_summary.order_count IS DISTINCT FROM 31
        OR v_summary.item_count IS DISTINCT FROM 60
        OR JSONB_ARRAY_LENGTH(v_summary.rows) IS DISTINCT FROM 3
        OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = '2025'
                AND j.raw_data ->> 'group_label' = '2025'
                AND (j.raw_data ->> 'total_value')::NUMERIC = 2499.40
                AND (j.raw_data ->> 'item_count')::BIGINT = 46
        ) OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' = '2030'
                AND j.raw_data ->> 'group_label' = '2030'
                AND (j.raw_data ->> 'order_count')::BIGINT = 6
                AND (j.raw_data ->> 'item_count')::BIGINT = 12
                AND (j.raw_data ->> 'invalid_completed_item_count')::BIGINT = 5
                AND j.raw_data ->> 'total_value' IS NULL
        ) OR NOT EXISTS (
            SELECT 1 FROM JSONB_ARRAY_ELEMENTS(v_summary.rows) AS j(raw_data)
            WHERE j.raw_data ->> 'group_key' IS NULL
                AND j.raw_data ->> 'group_label' = 'Unknown date'
                AND (j.raw_data ->> 'order_count')::BIGINT = 2
                AND (j.raw_data ->> 'total_value')::NUMERIC = 10
        )
    THEN RAISE EXCEPTION 'FAIL: Multiple years and unknown year';
    END IF;

    RAISE NOTICE 'PASS: Multiple years and unknown year';

    SELECT * INTO STRICT v_summary
    FROM public.get_sale_order_summary(
        1, DATE '2030-06-18', DATE '2030-06-18', p_group_by => 'items'
    );

    IF v_summary.total_value IS DISTINCT FROM 0.12345678901234567890
        OR JSONB_TYPEOF(v_summary.rows -> 0 -> 'value') IS DISTINCT FROM 'string'
        OR v_summary.rows -> 0 ->> 'value' IS DISTINCT FROM '0.12345678901234567890'
        OR v_summary.rows -> 0 ->> 'name' IS DISTINCT FROM 'Fixture precise'
        OR v_summary.rows -> 0 ->> 'type' IS DISTINCT FROM 'Fixture precise'
        OR v_summary.rows -> 0 ->> 'price' IS DISTINCT FROM '0.12345678901234567890'
        OR v_summary.rows -> 0 ->> 'datetime' IS NULL
        OR (v_summary.rows -> 0 -> 'quantity_is_valid') IS DISTINCT FROM 'true'::JSONB
        OR (v_summary.rows -> 0 -> 'price_is_valid') IS DISTINCT FROM 'true'::JSONB
        OR (v_summary.rows -> 0 -> 'value_is_valid') IS DISTINCT FROM 'true'::JSONB
        OR (v_summary.rows -> 0) ? 'password'
        OR (v_summary.rows -> 0) ? 'dob'
        OR (v_summary.rows -> 0) ? 'email'
    THEN RAISE EXCEPTION 'FAIL: Exact JSONB numeric or privacy';
    END IF;

    RAISE NOTICE 'PASS: Exact JSONB decimal and no sensitive member fields';
    RAISE NOTICE 'All analytics tests passed';
END;
$$;

ROLLBACK;
