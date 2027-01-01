const commentModel = require("../models/commentModel");
const { resolveDatabaseError } = require("../utils/databaseError");

const isValidId = (id) =>
  /^[1-9]\d*$/.test(id);

const getComments = async (req, res) => {
  if (!isValidId(req.params.reviewId)) {
    return res.status(400).json({
      success: false,
      message: "Invalid review ID."
    });
  }

  try {
    const comments = await commentModel.getComments(req.user.id, req.params.reviewId);
    res.json({ success: true, comments });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

const createComment = async (req, res) => {
  if (!isValidId(req.params.reviewId)) {
    return res.status(400).json({
      success: false,
      message: "Invalid review ID."
    });
  }

  if (!req.body || typeof req.body !== "object" || Array.isArray(req.body)) {
    return res.status(400).json({
      success: false,
      message: "Invalid comment request."
    });
  }

  const { commentText = null, parentCommentId = null } = req.body;

  if (
    (commentText !== null && typeof commentText !== "string") ||
    (parentCommentId !== null && !["string", "number"].includes(typeof parentCommentId))
  ) {
    return res.status(400).json({
      success: false,
      message: "Invalid comment request."
    });
  }

  try {
    const result = await commentModel.createComment(
      req.user.id,
      req.params.reviewId,
      commentText,
      parentCommentId
    );

    res.status(201).json({ success: true, ...result });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

const deleteComment = async (req, res) => {
  if (!isValidId(req.params.commentId)) {
    return res.status(400).json({
      success: false,
      message: "Invalid comment ID."
    });
  }

  try {
    const result = await commentModel.deleteComment(req.user.id, req.params.commentId);
    res.json({ success: true, ...result });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

module.exports = { getComments, createComment, deleteComment };
