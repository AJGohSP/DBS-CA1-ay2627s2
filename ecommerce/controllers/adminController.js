const adminModel = require("../models/adminModel");

const getSaleOrderSummary = async (req, res) => {
  try {
    const data = await adminModel.getSaleOrderSummary();
    res.json({ success: true, data });
  } catch (err) {
    console.error(err);
    res.status(500).json({ success: false, message: "Server error." });
  }
};

module.exports = { getSaleOrderSummary };
