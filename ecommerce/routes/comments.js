const express = require("express");
const router = express.Router();

const commentController = require("../controllers/commentController");
const { verifyToken } = require("../middleware/auth");

router.get("/review/:reviewId/comments", verifyToken, commentController.getComments);
router.post("/review/:reviewId/comments", verifyToken, commentController.createComment);
router.delete("/comment/:commentId", verifyToken, commentController.deleteComment);

module.exports = router;
