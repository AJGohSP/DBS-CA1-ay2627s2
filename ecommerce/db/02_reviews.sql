BEGIN;

CREATE OR REPLACE PROCEDURE public.create_review(
    IN p_actor_id INTEGER,
    IN p_product_id INTEGER,
    IN p_rating NUMERIC,
    IN p_review_text TEXT,
    OUT review_id INTEGER
)
LANGUAGE PLPGSQL
SECURITY INVOKER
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


CREATE OR REPLACE PROCEDURE public.update_review(
    IN p_actor_id INTEGER,
    IN p_review_id INTEGER,
    IN p_rating NUMERIC,
    IN p_review_text TEXT,
    OUT updated_review_id INTEGER
)
LANGUAGE PLPGSQL
SECURITY INVOKER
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


CREATE OR REPLACE PROCEDURE public.delete_review(
    IN p_actor_id INTEGER,
    IN p_review_id INTEGER,
    OUT deleted_review_id INTEGER
)
LANGUAGE PLPGSQL
SECURITY INVOKER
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


CREATE OR REPLACE FUNCTION public.get_reviews(
    p_actor_id INTEGER
)
RETURNS TABLE (
    id INTEGER,
    product_id INTEGER,
    product_name VARCHAR,
    rating SMALLINT,
    review_text TEXT,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE PLPGSQL
STABLE
SECURITY INVOKER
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

COMMIT;
