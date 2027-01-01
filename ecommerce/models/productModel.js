const { query } = require("../config/database");

const productFields = `
  p.id,
  p.name,
  p.description,
  p.unit_price,
  p.stock_quantity,
  p.country,
  p.product_type,
  p.image_url,
  p.manufactured_on::TEXT AS manufactured_on,
  CASE
    WHEN p.unit_price >= 0 AND p.unit_price < 'Infinity'::NUMERIC
    THEN ROUND(p.unit_price, 2)::TEXT
  END AS display_price,
  CASE
    WHEN p.stock_quantity = 0 THEN 'out'
    WHEN p.stock_quantity > 0 AND p.stock_quantity < 20 THEN 'low'
    WHEN p.stock_quantity >= 20 AND p.stock_quantity < 'Infinity'::NUMERIC THEN 'in_stock'
    ELSE 'unknown'
  END AS stock_status
`;

const getAllProducts = async (search = "", productType = "", sort = "default") => {
  const result = await query(
    `SELECT ${productFields}
     FROM public.product AS p
     WHERE (
       $1::TEXT = ''
       OR STRPOS(LOWER(p.name), LOWER($1::TEXT)) > 0
       OR STRPOS(LOWER(p.description), LOWER($1::TEXT)) > 0
     )
       AND ($2::TEXT = '' OR p.product_type = $2::TEXT)
     ORDER BY
       CASE WHEN $3::TEXT = 'price-asc' AND p.unit_price >= 0 AND p.unit_price < 'Infinity'::NUMERIC
         THEN p.unit_price END ASC NULLS LAST,
       CASE WHEN $3::TEXT = 'price-desc' AND p.unit_price >= 0 AND p.unit_price < 'Infinity'::NUMERIC
         THEN p.unit_price END DESC NULLS LAST,
       CASE WHEN $3::TEXT = 'name-asc' THEN LOWER(p.name) END ASC NULLS LAST,
       p.id`,
    [search, productType, sort]
  );

  return result.rows;
};

const getProductById = async (id) => {
  const result = await query(
    `SELECT ${productFields}
     FROM public.product AS p
     WHERE p.id = $1::INTEGER`,
    [id]
  );

  return result.rows[0];
};

const getProductWithReviews = async (id) => {
  const product = await getProductById(id);

  if (!product) {
    return { product, reviews: [] };
  }

  const reviews = await query(
    `SELECT r.id, r.rating, r.review_text, r.created_at, r.updated_at,
            m.username AS member_username
     FROM public.review AS r
     JOIN public.member AS m ON r.member_id = m.id
     WHERE r.product_id = $1::INTEGER
     ORDER BY r.updated_at DESC, r.id DESC`,
    [id]
  );

  return { product, reviews: reviews.rows };
};

module.exports = { getAllProducts, getProductById, getProductWithReviews };
