const { query } = require("../config/database");

const getSaleOrderSummary = async () => {
  const result = await query("SELECT * FROM public.get_sale_order_summary()");
  return result.rows;
};

module.exports = { getSaleOrderSummary };
