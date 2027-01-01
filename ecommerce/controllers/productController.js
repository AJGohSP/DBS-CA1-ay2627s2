const productModel = require("../models/productModel");
const { resolveDatabaseError } = require("../utils/databaseError");

const getAllProducts = async (req, res) => {
  const { search = "", productType = "", sort = "default" } = req.query;

  if (
    typeof search !== "string" ||
    typeof productType !== "string" ||
    typeof sort !== "string" ||
    !["default", "price-asc", "price-desc", "name-asc"].includes(sort)
  ) {
    return res.status(400).json({
      success: false,
      message: "Invalid catalogue filters."
    });
  }

  try {
    const products = await productModel.getAllProducts(search, productType, sort);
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
    const data = await productModel.getProductWithReviews(req.user.id, id);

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