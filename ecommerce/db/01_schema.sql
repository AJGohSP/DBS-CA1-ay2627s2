BEGIN;

CREATE TABLE public.review (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    member_id INTEGER NOT NULL REFERENCES public.member (id) ON DELETE RESTRICT,
    product_id INTEGER NOT NULL REFERENCES public.product (id) ON DELETE RESTRICT,
    rating SMALLINT NOT NULL,
    review_text TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT review_member_product_uq UNIQUE (member_id, product_id),

    CONSTRAINT review_rating_ck CHECK (rating BETWEEN 1 AND 5),

    CONSTRAINT review_text_ck CHECK (review_text ~ '[^[:space:]]'),

    CONSTRAINT review_time_ck CHECK (
        ISFINITE(created_at)
            AND ISFINITE(updated_at)
            AND updated_at >= created_at
    )
);

CREATE TABLE public.comment (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    review_id INTEGER NOT NULL REFERENCES public.review (id) ON DELETE CASCADE,
    member_id INTEGER NOT NULL REFERENCES public.member (id) ON DELETE RESTRICT,
    parent_comment_id INTEGER,
    comment_text TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    deleted_at TIMESTAMPTZ,

    CONSTRAINT comment_review_id_uq UNIQUE (review_id, id),

    CONSTRAINT comment_parent_fk
        FOREIGN KEY (review_id, parent_comment_id)
        REFERENCES public.comment (review_id, id)
    MATCH SIMPLE ON DELETE NO ACTION,

    CONSTRAINT comment_not_self_ck CHECK (
        parent_comment_id IS NULL
            OR parent_comment_id <> id
    ),

    CONSTRAINT comment_content_ck CHECK (
        (
            deleted_at IS NULL
                AND comment_text IS NOT NULL
                AND comment_text ~ '[^[:space:]]'
        ) OR (
            deleted_at IS NOT NULL
                AND comment_text IS NULL
        )
    ),

    CONSTRAINT comment_time_ck CHECK (
        ISFINITE(created_at)
            AND (
                deleted_at IS NULL
                    OR (
                        ISFINITE(deleted_at)
                            AND deleted_at >= created_at
                    )
            )
    )
);

CREATE INDEX review_product_updated_idx
    ON public.review (product_id, updated_at DESC, id DESC);

CREATE INDEX comment_review_parent_created_idx
    ON public.comment (review_id, parent_comment_id, created_at, id);

COMMIT;
