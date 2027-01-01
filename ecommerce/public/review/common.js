function getResourceId(parameter) {
  const values = new URLSearchParams(window.location.search).getAll(parameter);

  if (values.length !== 1 || !/^[1-9]\d*$/.test(values[0])) {
    throw new Error(`Invalid or missing ${parameter === "productId" ? "product" : "review"} ID.`);
  }

  return values[0];
}

function showReviewMessage(text, type = "error") {
  const message = document.getElementById("message");
  message.textContent = text;
  message.className = `message ${type}`;
}

function hideReviewMessage() {
  const message = document.getElementById("message");
  message.textContent = "";
  message.className = "message hidden";
}

function productUrl(productId) {
  return `/product/retrieve/${encodeURIComponent(productId)}/`;
}

function setReviewProduct(productId, productName) {
  const link = document.getElementById("productLink");
  link.href = productUrl(productId);
  link.textContent = productName || "Unnamed product";
}

function getReviewFormValues() {
  return {
    rating: document.getElementById("rating").value,
    reviewText: document.getElementById("reviewText").value
  };
}

function reviewMutation(path, method, payload) {
  const options = { method };

  if (payload !== undefined) {
    options.headers = { "Content-Type": "application/json" };
    options.body = JSON.stringify(payload);
  }

  return requestApi(path, options);
}

function returnToReviews(status) {
  window.location.href = `/review/retrieve/all/?status=${encodeURIComponent(status)}`;
}
