const { query } = require("../config/database");

const getReviews = async (actorId) => {
  const result = await query(
    "SELECT * FROM public.get_reviews($1::INTEGER)",
    [actorId]
  );

  return result.rows;
};

const getReviewById = async (actorId, reviewId) => {
  const result = await query(
    `SELECT *
     FROM public.get_reviews($1::INTEGER)
     WHERE id = $2::INTEGER`,
    [actorId, reviewId]
  );

  return result.rows[0];
};

const createReview = async (actorId, productId, rating, reviewText) => {
  const result = await query(
    "CALL public.create_review($1::INTEGER, $2::INTEGER, $3::NUMERIC, $4::TEXT, NULL)",
    [actorId, productId, rating, reviewText]
  );

  return result.rows[0];
};

const updateReview = async (actorId, reviewId, rating, reviewText) => {
  const result = await query(
    "CALL public.update_review($1::INTEGER, $2::INTEGER, $3::NUMERIC, $4::TEXT, NULL)",
    [actorId, reviewId, rating, reviewText]
  );

  return result.rows[0];
};

const deleteReview = async (actorId, reviewId) => {
  const result = await query(
    "CALL public.delete_review($1::INTEGER, $2::INTEGER, NULL)",
    [actorId, reviewId]
  );

  return result.rows[0];
};

module.exports = {
  getReviews,
  getReviewById,
  createReview,
  updateReview,
  deleteReview
};
