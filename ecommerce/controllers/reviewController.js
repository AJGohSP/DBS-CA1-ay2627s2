const reviewModel = require("../models/reviewModel");
const { resolveDatabaseError } = require("../utils/databaseError");

const isNumericParameter = (value) =>
  value == null || typeof value === "number" || typeof value === "string";

const isTextParameter = (value) =>
  value == null || typeof value === "string";

const isValidReviewId = (id) =>
  /^[1-9]\d*$/.test(id);

const isValidReviewPayload = (body) =>
  body != null &&
  typeof body === "object" &&
  !Array.isArray(body) &&
  isNumericParameter(body.rating) &&
  isTextParameter(body.reviewText);

const getReviews = async (req, res) => {
  try {
    const reviews = await reviewModel.getReviews(req.user.id);

    res.json({ success: true, reviews });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

const getReviewById = async (req, res) => {
  if (!isValidReviewId(req.params.reviewId)) {
    return res.status(400).json({
      success: false,
      message: "Invalid review ID."
    });
  }

  try {
    const review = await reviewModel.getReviewById(
      req.user.id,
      req.params.reviewId
    );

    if (!review) {
      return res.status(404).json({
        success: false,
        message: "Review not found."
      });
    }

    res.json({ success: true, review });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

const createReview = async (req, res) => {
  if (!isValidReviewPayload(req.body) || !isNumericParameter(req.body.productId)) {
    return res.status(400).json({
      success: false,
      message: "Invalid review request."
    });
  }

  const { productId, rating, reviewText } = req.body;

  try {
    const { reviewId } = await reviewModel.createReview(
      req.user.id,
      productId,
      rating,
      reviewText
    );

    res.status(201).json({
      success: true,
      reviewId
    });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

const updateReview = async (req, res) => {
  if (!isValidReviewId(req.params.reviewId)) {
    return res.status(400).json({
      success: false,
      message: "Invalid review ID."
    });
  }

  if (!isValidReviewPayload(req.body)) {
    return res.status(400).json({
      success: false,
      message: "Invalid review request."
    });
  }

  const { rating, reviewText } = req.body;

  try {
    const { updatedReviewId } = await reviewModel.updateReview(
      req.user.id,
      req.params.reviewId,
      rating,
      reviewText
    );

    res.json({
      success: true,
      updatedReviewId
    });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

const deleteReview = async (req, res) => {
  if (!isValidReviewId(req.params.reviewId)) {
    return res.status(400).json({
      success: false,
      message: "Invalid review ID."
    });
  }

  try {
    const { deletedReviewId } = await reviewModel.deleteReview(
      req.user.id,
      req.params.reviewId
    );

    res.json({
      success: true,
      deletedReviewId
    });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

module.exports = {
  getReviews,
  getReviewById,
  createReview,
  updateReview,
  deleteReview
};
