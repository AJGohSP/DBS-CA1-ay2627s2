let latestRequest = 0;
let filterTimer;

document.addEventListener("DOMContentLoaded", () => {
  if (initSession()) {
    loadProducts(++latestRequest);
  }
});

async function loadProducts(requestId) {
  const grid = document.getElementById("productGrid");
  const count = document.getElementById("productCount");
  const message = document.getElementById("message");

  const params = new URLSearchParams({
    search: document.getElementById("searchInput").value,
    productType: document.getElementById("categoryFilter").value,
    sort: document.getElementById("sortFilter").value
  });

  grid.replaceChildren();
  count.textContent = "Loading products...";
  message.className = "message hidden";

  try {
    const data = await requestApi(`/api/product/retrieve/all?${params}`);

    if (requestId === latestRequest) {
      renderProducts(data.products);
    }
  } catch (err) {
    if (requestId === latestRequest) {
      count.textContent = "Unable to load products.";
      message.textContent = err.message;
      message.className = "message error";
    }
  }
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const count = document.getElementById("productCount");

  grid.replaceChildren();
  count.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;

  if (products.length === 0) {
    const empty = createElement("div", "no-results");
    empty.append(
      createElement("h3", "", "No products found"),
      createElement("p", "", "Try adjusting your search or filter.")
    );
    grid.append(empty);
    return;
  }

  for (const product of products) {
    const card = createElement("article", "product-card");
    const image = createElement("div", "product-image-wrapper");

    image.append(
      createElement("div", "product-image-placeholder", "🍶"),
      createElement("span", "product-type-badge", product.productType || "Bottle")
    );

    const body = createElement("div", "product-body");
    const meta = createElement("div", "product-meta");
    meta.append(
      createElement("span", "product-price", productPrice(product)),
      createElement("span", `product-stock ${product.stockStatus}`, productStock(product))
    );

    const details = createElement("a", "btn-review", "View product & reviews");
    details.href = `/product/retrieve/${encodeURIComponent(product.id)}/`;

    body.append(
      createElement("h2", "product-name", product.name || "Unnamed product"),
      createElement("p", "product-description", product.description || "No description available."),
      createElement("p", "product-country", `Made in ${product.country || "N/A"}`),
      meta,
      details
    );

    card.append(image, body);
    grid.append(card);
  }
}

function filterProducts() {
  const requestId = ++latestRequest;

  clearTimeout(filterTimer);
  filterTimer = setTimeout(() => loadProducts(requestId), 200);
}
