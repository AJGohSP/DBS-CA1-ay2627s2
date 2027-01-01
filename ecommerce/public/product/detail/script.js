document.addEventListener("DOMContentLoaded", async () => {
  if (!initSession()) {
    return;
  }

  const match = /^\/product\/retrieve\/([1-9]\d*)\/?$/.exec(window.location.pathname);
  const message = document.getElementById("message");

  if (!match) {
    message.textContent = "Invalid product ID.";
    message.className = "message error";
    return;
  }

  try {
    const { product, reviews } = await requestApi(`/api/product/retrieve/${match[1]}`);
    renderProduct(product);
    renderReviews(reviews);

    message.className = "message hidden";
    document.getElementById("productContent").classList.remove("hidden");
  } catch (err) {
    message.textContent = err.message;
    message.className = "message error";
  }
});

function renderProduct(product) {
  document.getElementById("productName").textContent = product.name || "Unnamed product";
  document.getElementById("productType").textContent = product.productType || "Bottle";
  document.getElementById("productDescription").textContent = product.description || "No description available.";
  document.getElementById("productCountry").textContent = product.country || "N/A";
  document.getElementById("productManufacturedOn").textContent = product.manufacturedOn || "N/A";
  document.getElementById("productPrice").textContent = productPrice(product);

  const stock = document.getElementById("productStock");
  stock.textContent = productStock(product);
  stock.className = `product-stock ${product.stockStatus}`;

  document.getElementById("writeReview").href = `/review/create/?productId=${encodeURIComponent(product.id)}`;
}

function renderReviews(reviews) {
  const list = document.getElementById("reviewList");
  document.getElementById("reviewHeading").textContent = `Product reviews (${reviews.length})`;
  list.replaceChildren();

  if (reviews.length === 0) {
    list.append(createElement("p", "", "No reviews yet."));
    return;
  }

  for (const review of reviews) {
    const card = createElement("article", "review-card");
    const meta = createElement("div", "review-meta");

    meta.append(
      createElement("strong", "", review.memberUsername || "Member"),
      createElement("span", "review-rating", `${review.rating}/5`)
    );

    card.append(
      meta,
      createElement("p", "review-date", `Updated ${new Date(review.updatedAt).toLocaleString()}`),
      createElement("p", "review-text", review.reviewText)
    );
    list.append(card);
  }
}
