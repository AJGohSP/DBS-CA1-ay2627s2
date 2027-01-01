const { query } = require("../config/database");

// Shared by product retrieval and individual thread retrieval.
// Cast BIGINT to text before JSONB parsing to preserve exact values.
const commentArray = `
  COALESCE(
    JSONB_AGG(
      TO_JSONB(c) || JSONB_BUILD_OBJECT('display_order', c.display_order::TEXT)
      ORDER BY c.display_order
    ),
    '[]'::JSONB
  )
`;

const getComments = async (actorId, reviewId) => {
  const result = await query(
    `SELECT ${commentArray} AS comments
     FROM public.get_comments($1::INTEGER, $2::INTEGER) AS c`,
    [actorId, reviewId]
  );

  return result.rows[0].comments;
};

const createComment = async (actorId, reviewId, commentText, parentCommentId) => {
  const result = await query(
    `CALL public.create_comment($1::INTEGER, $2::INTEGER, $3::TEXT, $4::INTEGER, NULL)`,
    [actorId, reviewId, commentText, parentCommentId]
  );

  return result.rows[0];
};

const deleteComment = async (actorId, commentId) => {
  const result = await query(
    `CALL public.delete_comment($1::INTEGER, $2::INTEGER, NULL, NULL)`,
    [actorId, commentId]
  );

  return result.rows[0];
};

module.exports = { commentArray, getComments, createComment, deleteComment };
