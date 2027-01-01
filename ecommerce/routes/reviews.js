const express = require("express");
const router = express.Router();

const reviewController = require("../controllers/reviewController");
const { verifyToken } = require("../middleware/auth");

router.use(verifyToken);

router.get("/", reviewController.getReviews);
router.get("/:reviewId", reviewController.getReviewById);

router.post("/", reviewController.createReview);
router.put("/:reviewId", reviewController.updateReview);
router.delete("/:reviewId", reviewController.deleteReview);

module.exports = router;
