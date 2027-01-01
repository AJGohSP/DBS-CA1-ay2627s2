const { query } = require("../config/database");

const getSaleOrderSummary = async (actorId, {
  startDate = null,
  endDate = null,
  status = "COMPLETED",
  productType = null,
  gender = null,
  ageGroup = null,
  groupBy = "product",
  sortBy = "value",
  sortDirection = "desc"
} = {}) => {
  const result = await query(
    `SELECT *
     FROM public.get_sale_order_summary(
       $1::INTEGER,
       $2::DATE,
       $3::DATE,
       $4::TEXT,
       $5::TEXT,
       $6::TEXT,
       $7::TEXT,
       $8::TEXT,
       $9::TEXT,
       $10::TEXT
     )`,
    [
      actorId,
      startDate,
      endDate,
      status,
      productType,
      gender,
      ageGroup,
      groupBy,
      sortBy,
      sortDirection
    ]
  );

  return result.rows[0];
};

module.exports = { getSaleOrderSummary };
