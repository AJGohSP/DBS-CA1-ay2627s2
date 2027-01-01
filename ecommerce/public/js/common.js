function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

function initSession() {
  if (!localStorage.getItem("token")) {
    logout();
    return false;
  }

  const username = document.getElementById("navUsername");

  if (username) {
    username.textContent = localStorage.getItem("username") || "User";
  }

  return true;
}

async function requestApi(path, options = {}) {
  const response = await fetch(path, {
    ...options,
    headers: {
      ...options.headers,
      Authorization: `Bearer ${localStorage.getItem("token")}`
    }
  });

  if (response.status === 401) {
    logout();
    throw new Error("Please log in again.");
  }

  let data;

  try {
    data = await response.json();
  } catch (err) {
    throw new Error("The server returned an invalid response.");
  }

  if (!response.ok || !data.success) {
    const error = new Error(data.message || "Request failed.");
    error.status = response.status;
    error.code = data.code;
    throw error;
  }

  return data;
}

function createElement(tag, className, text) {
  const element = document.createElement(tag);

  if (className) {
    element.className = className;
  }

  if (text != null) {
    element.textContent = text;
  }

  return element;
}

function productPrice(product) {
  return product.displayPrice == null ? "Price unavailable" : `S$${product.displayPrice}`;
}

function productStock(product) {
  if (product.stockStatus === "out") {
    return "Out of stock";
  }

  if (product.stockStatus === "unknown") {
    return "Stock unavailable";
  }

  return `${product.stockQuantity} in stock`;
}
