BEGIN;

DO $$
DECLARE
    r1 INTEGER;
    r2 INTEGER;
    root_id INTEGER;
    child_id INTEGER;
    deep_id INTEGER;
    second_root_id INTEGER;
    sibling_id INTEGER;
    other_root_id INTEGER;
    live_reply_id INTEGER;
    result_id INTEGER;
    result_deletion_outcome TEXT;
BEGIN
    CALL public.create_review(2, 1, 5, 'First review', r1);
    CALL public.create_review(3, 2, 4, 'Second review', r2);

    -- Empty review thread
    IF EXISTS (
        SELECT 1 FROM public.get_comments(2, r1)
    )
    THEN RAISE EXCEPTION 'FAIL: Empty thread';
    END IF;

    RAISE NOTICE 'PASS: Empty thread';

    -- Review author's root comment
    BEGIN
        CALL public.create_comment(2, r1, 'Own review root', NULL, result_id);

        RAISE EXCEPTION 'FAIL: Own review root accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Review author root rejected';
    END;

    -- Build two independent review threads
    CALL public.create_comment(3, r1, 'Root', NULL, root_id);
    CALL public.create_comment(3, r1, 'Own reply', root_id, child_id);
    CALL public.create_comment(2, r1, 'Review author reply', child_id, deep_id);
    CALL public.create_comment(3, r1, 'Second root', NULL, second_root_id);
    CALL public.create_comment(3, r1, 'Sibling', root_id, sibling_id);
    CALL public.create_comment(2, r2, 'Other review root', NULL, other_root_id);

    IF NOT EXISTS (
        SELECT 1 FROM public.comment
        WHERE id = root_id
            AND review_id = r1
            AND member_id = 3
            AND parent_comment_id IS NULL
            AND comment_text = 'Root'
            AND deleted_at IS NULL
    ) OR NOT EXISTS (
        SELECT 1 FROM public.comment
        WHERE id = child_id
            AND member_id = 3
            AND parent_comment_id = root_id
    ) OR NOT EXISTS (
        SELECT 1 FROM public.comment
        WHERE id = deep_id
            AND member_id = 2
            AND parent_comment_id = child_id
    )
    THEN RAISE EXCEPTION 'FAIL: Root and nested creation';
    END IF;

    RAISE NOTICE 'PASS: Root and nested creation';

    -- Review author replying to their own comment
    BEGIN
        CALL public.create_comment(2, r1, 'Own reply', deep_id, result_id);

        RAISE EXCEPTION 'FAIL: Review author own reply accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Review author own reply rejected';
    END;

    -- Input and target validation
    BEGIN
        CALL public.create_comment(-1, r1, 'Invalid actor', NULL, result_id);

        RAISE EXCEPTION 'FAIL: Invalid actor accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Invalid actor rejected';
    END;

    BEGIN
        CALL public.create_comment(3, NULL, 'Invalid review', NULL, result_id);

        RAISE EXCEPTION 'FAIL: Null review ID accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Null review ID rejected';
    END;

    BEGIN
        CALL public.create_comment(3, r1, 'Invalid parent', -1, result_id);

        RAISE EXCEPTION 'FAIL: Invalid parent ID accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Invalid parent ID rejected';
    END;

    BEGIN
        CALL public.create_comment(3, r1, '   ', NULL, result_id);

        RAISE EXCEPTION 'FAIL: Blank text accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1001'
        THEN RAISE NOTICE 'PASS: Blank text rejected';
    END;

    BEGIN
        CALL public.create_comment(3, 2147483647, 'Missing review', NULL, result_id);

        RAISE EXCEPTION 'FAIL: Missing review accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1002'
        THEN RAISE NOTICE 'PASS: Missing review rejected';
    END;

    BEGIN
        CALL public.create_comment(3, r1, 'Missing parent', 2147483647, result_id);

        RAISE EXCEPTION 'FAIL: Missing parent accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1002'
        THEN RAISE NOTICE 'PASS: Missing parent rejected';
    END;

    BEGIN
        CALL public.create_comment(2, r2, 'Cross-review reply', root_id, result_id);

        RAISE EXCEPTION 'FAIL: Cross-review parent accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1002'
        THEN RAISE NOTICE 'PASS: Cross-review parent rejected';
    END;

    -- Controlled test timestamps: tie between roots, sibling before child.
    -- Direct fixture update is confined to this rolled-back test.
    UPDATE public.comment
    SET created_at = TIMESTAMPTZ '2026-01-01 00:00:02+00'
    WHERE review_id = r1;

    UPDATE public.comment
    SET created_at = TIMESTAMPTZ '2026-01-01 00:00:00+00'
    WHERE id IN (root_id, second_root_id);

    UPDATE public.comment
    SET created_at = TIMESTAMPTZ '2026-01-01 00:00:01+00'
    WHERE id = sibling_id;

    IF (
        SELECT ARRAY_AGG(c.id ORDER BY c.display_order)
        FROM public.get_comments(2, r1) AS c
    ) IS DISTINCT FROM ARRAY[root_id, sibling_id, child_id, deep_id, second_root_id]
        OR (
            SELECT ARRAY_AGG(c.depth ORDER BY c.display_order)
            FROM public.get_comments(2, r1) AS c
        ) IS DISTINCT FROM ARRAY[0, 1, 1, 2, 0]
        OR (
            SELECT ARRAY_AGG(c.display_order ORDER BY c.display_order)
            FROM public.get_comments(2, r1) AS c
        ) IS DISTINCT FROM ARRAY[1, 2, 3, 4, 5]::BIGINT[]
    THEN RAISE EXCEPTION 'FAIL: Depth-first order';
    END IF;

    IF (SELECT COUNT(*) FROM public.get_comments(2, r2)) <> 1 OR NOT EXISTS (
        SELECT 1 FROM public.get_comments(2, r2)
        WHERE id = other_root_id
            AND review_id = r2
            AND depth = 0
    )
    THEN RAISE EXCEPTION 'FAIL: Review-scoped retrieval';
    END IF;

    RAISE NOTICE 'PASS: Depth-first order, depth, tie-break and review scope';

    -- Derived permissions, including author identity and text
    IF NOT EXISTS (
        SELECT 1 FROM public.get_comments(2, r1)
        WHERE id = root_id
            AND member_id = 3
            AND username IS NOT NULL
            AND comment_text = 'Root'
            AND NOT is_deleted
            AND can_reply
            AND NOT can_delete
    ) OR NOT EXISTS (
        SELECT 1 FROM public.get_comments(2, r1)
        WHERE id = deep_id
            AND NOT can_reply
            AND can_delete
    ) OR NOT EXISTS (
        SELECT 1 FROM public.get_comments(3, r1)
        WHERE id = root_id
            AND can_reply
            AND can_delete
    ) OR NOT EXISTS (
        SELECT 1 FROM public.get_comments(3, r1)
        WHERE id = deep_id
            AND can_reply
            AND NOT can_delete
    )
    THEN RAISE EXCEPTION 'FAIL: Derived permissions';
    END IF;

    RAISE NOTICE 'PASS: Derived permissions';

    -- Retrieval validation
    BEGIN
        PERFORM 1 FROM public.get_comments(-1, r1);

        RAISE EXCEPTION 'FAIL: Invalid retrieval actor accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Invalid retrieval actor rejected';
    END;

    BEGIN
        PERFORM 1 FROM public.get_comments(2, 2147483647);

        RAISE EXCEPTION 'FAIL: Missing retrieval review accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1002'
        THEN RAISE NOTICE 'PASS: Missing retrieval review rejected';
    END;

    -- Unauthorized deletion
    BEGIN
        CALL public.delete_comment(2, root_id, result_id, result_deletion_outcome);

        RAISE EXCEPTION 'FAIL: Unauthorized deletion accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1003'
        THEN RAISE NOTICE 'PASS: Unauthorized deletion rejected';
    END;

    -- Hard-delete a leaf below a live parent
    CALL public.create_comment(3, r1, 'Temporary leaf', second_root_id, live_reply_id);
    CALL public.delete_comment(3, live_reply_id, result_id, result_deletion_outcome);

    IF result_id IS DISTINCT FROM live_reply_id
        OR result_deletion_outcome IS DISTINCT FROM 'deleted'
        OR EXISTS (
            SELECT 1 FROM public.comment
            WHERE id = live_reply_id
        ) OR NOT EXISTS (
            SELECT 1 FROM public.comment
            WHERE id = second_root_id
                AND deleted_at IS NULL
        )
    THEN RAISE EXCEPTION 'FAIL: Leaf deletion or live parent preservation';
    END IF;

    RAISE NOTICE 'PASS: Leaf deletion and live parent preservation';

    -- Hard-deleted target no longer exists
    BEGIN
        CALL public.delete_comment(3, live_reply_id, result_id, result_deletion_outcome);

        RAISE EXCEPTION 'FAIL: Missing comment accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1002'
        THEN RAISE NOTICE 'PASS: Missing comment rejected';
    END;

    -- Tombstone a root with replies
    CALL public.delete_comment(3, root_id, result_id, result_deletion_outcome);

    IF result_id IS DISTINCT FROM root_id
        OR result_deletion_outcome IS DISTINCT FROM 'tombstoned'
        OR NOT EXISTS (
            SELECT 1 FROM public.comment
            WHERE id = root_id
                AND member_id = 3
                AND comment_text IS NULL
                AND deleted_at >= created_at
        ) OR NOT EXISTS (
            SELECT 1 FROM public.get_comments(2, r1)
            WHERE id = root_id
                AND member_id IS NULL
                AND username IS NULL
                AND comment_text IS NULL
                AND is_deleted
                AND NOT can_reply
                AND NOT can_delete
                AND depth = 0
        ) OR NOT EXISTS (
            SELECT 1 FROM public.get_comments(3, r1)
            WHERE id = root_id
                AND is_deleted
                AND NOT can_reply
                AND NOT can_delete
        ) OR (SELECT COUNT(*) FROM public.get_comments(2, r1)) <> 5
    THEN RAISE EXCEPTION 'FAIL: Tombstone or descendant preservation';
    END IF;

    RAISE NOTICE 'PASS: Tombstone, masking and descendant preservation';

    -- Reply to a removed parent
    BEGIN
        CALL public.create_comment(3, r1, 'Removed parent', root_id, result_id);

        RAISE EXCEPTION 'FAIL: Removed parent accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1004'
        THEN RAISE NOTICE 'PASS: Removed parent rejected';
    END;

    -- Repeated tombstone deletion
    BEGIN
        CALL public.delete_comment(3, root_id, result_id, result_deletion_outcome);

        RAISE EXCEPTION 'FAIL: Repeated tombstone deletion accepted';
    EXCEPTION
        WHEN SQLSTATE 'P1004'
        THEN RAISE NOTICE 'PASS: Repeated tombstone deletion rejected';
    END;

    -- Removing one child must not prune a nonempty tombstone
    CALL public.delete_comment(3, sibling_id, result_id, result_deletion_outcome);

    IF result_deletion_outcome IS DISTINCT FROM 'deleted' OR NOT EXISTS (
        SELECT 1 FROM public.comment
        WHERE id = root_id
            AND deleted_at IS NOT NULL
    ) OR NOT EXISTS (
        SELECT 1 FROM public.comment
        WHERE id = child_id
            AND parent_comment_id = root_id
    )
    THEN RAISE EXCEPTION 'FAIL: Nonempty tombstone preservation';
    END IF;

    RAISE NOTICE 'PASS: Nonempty tombstone preservation';

    -- Tombstone the middle node; live descendants remain replyable
    CALL public.delete_comment(3, child_id, result_id, result_deletion_outcome);
    CALL public.create_comment(3, r1, 'Reply under live descendant', deep_id, live_reply_id);

    IF result_deletion_outcome IS DISTINCT FROM 'tombstoned' OR NOT EXISTS (
        SELECT 1 FROM public.get_comments(3, r1)
        WHERE id = live_reply_id
            AND parent_comment_id = deep_id
            AND depth = 3
            AND NOT is_deleted
            AND can_reply
            AND can_delete
    )
    THEN RAISE EXCEPTION 'FAIL: Reply to live descendant';
    END IF;

    RAISE NOTICE 'PASS: Reply to live descendant';

    -- Final leaf deletion removes three childless tombstone ancestors
    CALL public.delete_comment(2, deep_id, result_id, result_deletion_outcome);

    IF result_deletion_outcome IS DISTINCT FROM 'tombstoned'
    THEN RAISE EXCEPTION 'FAIL: Deep tombstone';
    END IF;

    CALL public.delete_comment(3, live_reply_id, result_id, result_deletion_outcome);

    IF result_id IS DISTINCT FROM live_reply_id
        OR result_deletion_outcome IS DISTINCT FROM 'deleted'
        OR EXISTS (
            SELECT 1 FROM public.comment
            WHERE id IN (root_id, child_id, deep_id, live_reply_id)
        ) OR (SELECT COUNT(*) FROM public.get_comments(3, r1)) <> 1
        OR NOT EXISTS (
            SELECT 1 FROM public.get_comments(3, r1)
            WHERE id = second_root_id
                AND NOT is_deleted
        ) OR NOT EXISTS (
            SELECT 1 FROM public.get_comments(2, r2)
            WHERE id = other_root_id
        )
    THEN RAISE EXCEPTION 'FAIL: Multi-level pruning';
    END IF;

    RAISE NOTICE 'PASS: Multi-level pruning and unrelated thread preservation';

    -- Entire review deletion still cascades its comments
    CALL public.delete_review(3, r2, result_id);

    IF EXISTS (
        SELECT 1 FROM public.comment
        WHERE review_id = r2
    ) OR NOT EXISTS (
        SELECT 1 FROM public.comment
        WHERE id = second_root_id
    )
    THEN RAISE EXCEPTION 'FAIL: Review cascade';
    END IF;

    RAISE NOTICE 'PASS: Review cascade';
    RAISE NOTICE 'All comment tests passed';
END;
$$;

ROLLBACK;
