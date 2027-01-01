const productModel = require("../models/productModel");
const { resolveDatabaseError } = require("../utils/databaseError");

const getAllProducts = async (req, res) => {
  try {
    const products = await productModel.getAllProducts();
    res.json({ success: true, products });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

const getProductById = async (req, res) => {
  const { id } = req.params;

  if (!/^[1-9]\d*$/.test(id)) {
    return res.status(400).json({
      success: false,
      message: "Invalid product ID."
    });
  }

  try {
    const data = await productModel.getProductWithReviews(id);

    if (!data.product) {
      return res.status(404).json({
        success: false,
        message: "Product not found."
      });
    }

    res.json({ success: true, ...data });
  } catch (err) {
    const { status, body } = resolveDatabaseError(err);
    res.status(status).json(body);
  }
};

module.exports = { getAllProducts, getProductById };