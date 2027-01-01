BEGIN;

DO $$
DECLARE
    r1 INTEGER;
    r2 INTEGER;
    c1 INTEGER;
    result_id INTEGER;
    unpurchased_product_id INTEGER;
    original_created_at TIMESTAMPTZ;
    original_updated_at TIMESTAMPTZ;
BEGIN
    -- Successful creation using completed purchases
    CALL public.create_review(2, 1, 5, 'Original review', r1);
    CALL public.create_review(3, 2, 1, 'Another review', r2);

    IF NOT EXISTS (
        SELECT 1 FROM public.review
        WHERE id = r1
            AND member_id = 2
            AND product_id = 1
            AND rating = 5
            AND review_text = 'Original review'
            AND created_at = updated_at
    )
    THEN RAISE EXCEPTION 'FAIL: Review creation';
    END IF;

    RAISE NOTICE 'PASS: Review creation';

    -- Member-scoped retrieval
    IF (SELECT COUNT(*) FROM public.get_reviews(2)) <> 1 OR NOT EXISTS (
        SELECT 1 FROM public.get_reviews(2)
        WHERE id = r1
    )
    THEN RAISE EXCEPTION 'FAIL: Member-scoped retrieval';
    END IF;

    RAISE NOTICE 'PASS: Member-scoped retrieval';

    -- Duplicate review
    BEGIN
        CALL public.create_review(2, 1, 5, 'Duplicate', result_id);

        RAISE EXCEPTION 'FAIL: Duplicate accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1004'
        THEN RAISE NOTICE 'PASS: Duplicate rejected';
    END;

    -- Find a product that member 2 has never ordered
    SELECT p.id
    INTO unpurchased_product_id
    FROM public.product AS p
    WHERE NOT EXISTS (
        SELECT 1
        FROM public.sale_order AS so
        INNER JOIN public.sale_order_item AS soi ON soi.sale_order_id = so.id
        WHERE so.member_id = 2
            AND soi.product_id = p.id
    )
    ORDER BY p.id
    LIMIT 1;

    IF NOT FOUND
    THEN RAISE EXCEPTION 'FAIL: No suitable test product';
    END IF;

    -- Purchase eligibility
    BEGIN
        CALL public.create_review(
            2, unpurchased_product_id, 5, 'Ineligible review', result_id
        );

        RAISE EXCEPTION 'FAIL: Ineligible review accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1005'
        THEN RAISE NOTICE 'PASS: Ineligible review rejected';
    END;

    -- Nonexistent product
    BEGIN
        CALL public.create_review(2, 2147483647, 5, 'Missing product', result_id);

        RAISE EXCEPTION 'FAIL: Nonexistent product accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1002'
        THEN RAISE NOTICE 'PASS: Nonexistent product rejected';
    END;

    -- Invalid actor
    BEGIN
        CALL public.create_review(-1, 1, 5, 'Invalid actor', result_id);

        RAISE EXCEPTION 'FAIL: Invalid actor accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Invalid actor rejected';
    END;

    -- Fractional rating
    BEGIN
        CALL public.update_review(2, r1, 4.5, 'Invalid rating', result_id);

        RAISE EXCEPTION 'FAIL: Fractional rating accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Fractional rating rejected';
    END;

    -- Nonfinite rating
    BEGIN
        CALL public.update_review(2, r1, 'NaN'::NUMERIC, 'Invalid rating', result_id);

        RAISE EXCEPTION 'FAIL: Nonfinite rating accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Nonfinite rating rejected';
    END;

    -- Blank review text
    BEGIN
        CALL public.update_review(2, r1, 4, '   ', result_id);

        RAISE EXCEPTION 'FAIL: Blank text accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Blank text rejected';
    END;

    -- Unauthorized update
    BEGIN
        CALL public.update_review(3, r1, 1, 'Unauthorized edit', result_id);

        RAISE EXCEPTION 'FAIL: Unauthorized update accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Unauthorized update rejected';
    END;

    -- Record original timestamps
    SELECT created_at, updated_at
    INTO original_created_at, original_updated_at
    FROM public.review
    WHERE id = r1;

    -- No-op update
    CALL public.update_review(2, r1, 5, 'Original review', result_id);

    IF result_id IS DISTINCT FROM r1 OR NOT EXISTS (
        SELECT 1 FROM public.review
        WHERE id = r1
            AND updated_at = original_updated_at
    )
    THEN RAISE EXCEPTION 'FAIL: No-op update';
    END IF;

    RAISE NOTICE 'PASS: No-op update';

    -- Successful update
    CALL public.update_review(2, r1, 4, 'Updated review', result_id);

    IF result_id IS DISTINCT FROM r1 OR NOT EXISTS (
        SELECT 1 FROM public.review
        WHERE id = r1
            AND member_id = 2
            AND product_id = 1
            AND rating = 4
            AND review_text = 'Updated review'
            AND created_at = original_created_at
            AND updated_at >= original_updated_at
    )
    THEN RAISE EXCEPTION 'FAIL: Review update';
    END IF;

    RAISE NOTICE 'PASS: Review update';

    -- Unauthorized deletion
    BEGIN
        CALL public.delete_review(3, r1, result_id);

        RAISE EXCEPTION 'FAIL: Unauthorized deletion accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Unauthorized deletion rejected';
    END;

    -- Create a comment thread for cascade verification
    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (r1, 3, 'Root comment')
    RETURNING id INTO c1;

    INSERT INTO public.comment (
        review_id, member_id, parent_comment_id, comment_text
    )
    VALUES (r1, 2, c1, 'Reply');

    -- Successful deletion
    CALL public.delete_review(2, r1, result_id);

    IF result_id IS DISTINCT FROM r1 OR EXISTS (
        SELECT 1 FROM public.review
        WHERE id = r1
    ) OR EXISTS (
        SELECT 1 FROM public.comment
        WHERE review_id = r1
    ) OR NOT EXISTS (
        SELECT 1 FROM public.review
        WHERE id = r2
    )
    THEN RAISE EXCEPTION 'FAIL: Review deletion';
    END IF;

    RAISE NOTICE 'PASS: Review deletion and comment cascade';

    -- Empty retrieval
    IF EXISTS (
        SELECT 1 FROM public.get_reviews(2)
    )
    THEN RAISE EXCEPTION 'FAIL: Empty retrieval';
    END IF;

    RAISE NOTICE 'PASS: Empty retrieval';

    -- Delete nonexistent review
    BEGIN
        CALL public.delete_review(2, r1, result_id);

        RAISE EXCEPTION 'FAIL: Missing review accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1002'
        THEN RAISE NOTICE 'PASS: Missing review rejected';
    END;

    -- Test purchases that have not been completed
    BEGIN
        CALL public.create_review(4, 4, 5, 'Packing order', result_id);

        RAISE EXCEPTION 'FAIL: Packing order accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1005'
        THEN RAISE NOTICE 'PASS: Packing order rejected';
    END;

    BEGIN
        CALL public.create_review(6, 9, 5, 'Cancelled order', result_id);

        RAISE EXCEPTION 'FAIL: Cancelled order accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1005'
        THEN RAISE NOTICE 'PASS: Cancelled order rejected';
    END;

    -- Test invalid purchase quantities
    DECLARE
        invalid_quantity NUMERIC;
    BEGIN
        FOR invalid_quantity IN
            SELECT UNNEST(ARRAY[
                0::NUMERIC,
                -1::NUMERIC,
                'NaN'::NUMERIC,
                'Infinity'::NUMERIC,
                '-Infinity'::NUMERIC
            ])
        LOOP
            UPDATE public.sale_order_item
            SET quantity = invalid_quantity
            WHERE id IN (1, 27);

            BEGIN
                CALL public.create_review(
                    2, 1, 5, 'Invalid quantity', result_id
                );

                RAISE EXCEPTION 'FAIL: Invalid quantity % accepted', invalid_quantity;
            EXCEPTION
                WHEN SQLSTATE 'P1005'
                THEN RAISE NOTICE 'PASS: Invalid quantity % rejected', invalid_quantity;
            END;
        END LOOP;
    END;

    -- One valid purchase is sufficient, regardless of price
    UPDATE public.sale_order_item
    SET quantity = 0.5
    WHERE id = 1;

    UPDATE public.product
    SET unit_price = -1
    WHERE id = 1;

    CALL public.create_review(
        2, 1, 5, 'Valid fractional purchase', result_id
    );

    IF NOT EXISTS (
        SELECT 1
        FROM public.review
        WHERE id = result_id
            AND member_id = 2
            AND product_id = 1
    )
    THEN RAISE EXCEPTION 'FAIL: Valid fractional purchase';
    END IF;

    RAISE NOTICE 'PASS: Fractional purchase despite invalid quantity and price';

    RAISE NOTICE 'All review tests passed';
END;
$$;

ROLLBACK;
