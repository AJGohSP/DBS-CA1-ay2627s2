BEGIN;

DO $$
DECLARE
    r1 INTEGER;
    r2 INTEGER;
    c1 INTEGER;
    c2 INTEGER;
BEGIN
    -- Create valid test records
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (2, 1, 5, 'Test review')
    RETURNING id INTO r1;

    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (3, 2, 4, 'Another test review')
    RETURNING id INTO r2;

    INSERT INTO public.comment (review_id, member_id, comment_text)
    VALUES (r1, 3, 'Root comment')
    RETURNING id INTO c1;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (r1, 2, c1, 'Reply')
    RETURNING id INTO c2;

    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (r1, 3, c2, 'Nested reply');

    RAISE NOTICE 'PASS: Valid records';

    -- Test duplicate review
    BEGIN
        INSERT INTO public.review (member_id, product_id, rating, review_text)
        VALUES (2, 1, 5, 'Duplicate');

        RAISE EXCEPTION 'FAIL: Duplicate review accepted';
    EXCEPTION
        WHEN UNIQUE_VIOLATION
        THEN RAISE NOTICE 'PASS: Duplicate review rejected';
    END;

    -- Test invalid rating
    BEGIN
        UPDATE public.review
        SET rating = 6
        WHERE id = r1;

        RAISE EXCEPTION 'FAIL: Invalid rating accepted';
    EXCEPTION
        WHEN CHECK_VIOLATION
        THEN RAISE NOTICE 'PASS: Invalid rating rejected';
    END;

    -- Test blank review
    BEGIN
        UPDATE public.review
        SET review_text = '   '
        WHERE id = r1;

        RAISE EXCEPTION 'FAIL: Blank review accepted';
    EXCEPTION
        WHEN CHECK_VIOLATION
        THEN RAISE NOTICE 'PASS: Blank review rejected';
    END;

    -- Test nonexistent product
    BEGIN
        UPDATE public.review
        SET product_id = -1
        WHERE id = r1;

        RAISE EXCEPTION 'FAIL: Invalid product accepted';
    EXCEPTION
        WHEN FOREIGN_KEY_VIOLATION
        THEN RAISE NOTICE 'PASS: Invalid product rejected';
    END;

    -- Test nonfinite timestamp
    BEGIN
        UPDATE public.review
        SET updated_at = 'infinity'
        WHERE id = r1;

        RAISE EXCEPTION 'FAIL: Infinite timestamp accepted';
    EXCEPTION
        WHEN CHECK_VIOLATION
        THEN RAISE NOTICE 'PASS: Infinite timestamp rejected';
    END;

    -- Test cross-review parent
    BEGIN
        INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
        VALUES (r2, 3, c1, 'Invalid reply');

        RAISE EXCEPTION 'FAIL: Cross-review parent accepted';
    EXCEPTION
        WHEN FOREIGN_KEY_VIOLATION
        THEN RAISE NOTICE 'PASS: Cross-review parent rejected';
    END;

    -- Test self-parent
    BEGIN
        UPDATE public.comment
        SET parent_comment_id = id
        WHERE id = c1;

        RAISE EXCEPTION 'FAIL: Self-parent accepted';
    EXCEPTION
        WHEN CHECK_VIOLATION
        THEN RAISE NOTICE 'PASS: Self-parent rejected';
    END;

    -- Test invalid tombstone state
    BEGIN
        UPDATE public.comment
        SET deleted_at = created_at
        WHERE id = c1;

        RAISE EXCEPTION 'FAIL: Invalid tombstone accepted';
    EXCEPTION
        WHEN CHECK_VIOLATION
        THEN RAISE NOTICE 'PASS: Invalid tombstone rejected';
    END;

    -- Test deleting parent with children
    BEGIN
        DELETE FROM public.comment
        WHERE id = c1;

        RAISE EXCEPTION 'FAIL: Parent deletion accepted';
    EXCEPTION
        WHEN FOREIGN_KEY_VIOLATION
        THEN RAISE NOTICE 'PASS: Parent deletion rejected';
    END;

    -- Test valid tombstone
    UPDATE public.comment
    SET comment_text = NULL, deleted_at = created_at
    WHERE id = c1;

    RAISE NOTICE 'PASS: Valid tombstone';

    -- Test review deletion cascade
    DELETE FROM public.review
    WHERE id = r1;

    IF EXISTS (
        SELECT 1 FROM public.comment
        WHERE review_id = r1
    )
    THEN RAISE EXCEPTION 'FAIL: Cascade deletion';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.review
        WHERE id = r2
    )
    THEN RAISE EXCEPTION 'FAIL: Unrelated review removed';
    END IF;

    RAISE NOTICE 'PASS: Cascade deletion';
    RAISE NOTICE 'All schema tests passed';
END;
$$;

ROLLBACK;
