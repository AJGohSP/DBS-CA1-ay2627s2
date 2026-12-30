BEGIN;

CREATE OR REPLACE PROCEDURE public.create_comment(
    IN p_actor_id INTEGER,
    IN p_review_id INTEGER,
    IN p_comment_text TEXT,
    IN p_parent_comment_id INTEGER,
    OUT comment_id INTEGER
)
LANGUAGE PLPGSQL
SECURITY INVOKER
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

CREATE OR REPLACE PROCEDURE public.delete_comment(
    IN p_actor_id INTEGER,
    IN p_comment_id INTEGER,
    OUT deleted_comment_id INTEGER,
    OUT deletion_outcome TEXT
)
LANGUAGE PLPGSQL
SECURITY INVOKER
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

COMMIT;

CREATE OR REPLACE FUNCTION public.get_comments(
    p_actor_id INTEGER,
    p_review_id INTEGER
)
RETURNS TABLE (
    id INTEGER,
    review_id INTEGER,
    parent_comment_id INTEGER,
    member_id INTEGER,
    username VARCHAR,
    comment_text TEXT,
    created_at TIMESTAMPTZ,
    is_deleted BOOLEAN,
    can_reply BOOLEAN,
    can_delete BOOLEAN,
    depth INTEGER,
    display_order BIGINT
)
LANGUAGE PLPGSQL
STABLE
SECURITY INVOKER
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
