const adminModel = require("../models/adminModel");
const { resolveDatabaseError } = require("../utils/databaseError");

const queryFields = [
  "startDate",
  "endDate",
  "status",
  "productType",
  "gender",
  "ageGroup",
  "groupBy",
  "sortBy",
  "sortDirection"
];

const getSaleOrderSummary = async (req, res) => {
  // Validate the request shape, not the analytics rules.
  for (const [key, value] of Object.entries(req.query)) {
    if (!queryFields.includes(key) || typeof value !== "string") {
      return res.status(400).json({
        success: false,
        message: "Invalid analytics query parameter."
      });
    }
  }

  try {
    const summary = await adminModel.getSaleOrderSummary(req.user.id, req.query);
    res.json({ success: true, summary });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

module.exports = { getSaleOrderSummary };
