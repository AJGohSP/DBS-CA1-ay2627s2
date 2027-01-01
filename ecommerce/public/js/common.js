function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

function initSession() {
  if (!localStorage.getItem("token")) {
    logout();
    return false;
  }

  renderCustomerNav();

  return true;
}

function renderCustomerNav() {
  const navbar = document.querySelector(".navbar");

  if (!navbar) {
    return;
  }

  navbar.innerHTML = `
    <a class="nav-brand" href="/product/retrieve/">
      <span class="nav-icon" aria-hidden="true">💧</span>
      <span>HydroMax Shop</span>
    </a>
    <div class="nav-links">
      <span class="nav-welcome">Welcome, <strong id="navUsername"></strong></span>
      <a href="/product/retrieve/" class="nav-link" data-section="products">Products</a>
      <a href="/review/retrieve/all/" class="nav-link" data-section="reviews">My Reviews</a>
      <button class="btn-logout" type="button">Logout</button>
    </div>
  `;

  navbar.querySelector("#navUsername").textContent = localStorage.getItem("username") || "User";

  for (const link of navbar.querySelectorAll(".nav-link")) {
    if (link.dataset.section === navbar.dataset.section) {
      link.setAttribute("aria-current", "location");
    }
  }

  navbar.querySelector(".btn-logout").addEventListener("click", logout);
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

function createRatingStars(rating) {
  const stars = createElement("span", "rating-stars");
  stars.setAttribute("role", "img");
  stars.setAttribute("aria-label", `${rating} out of 5 stars`);

  for (let value = 1; value <= 5; value++) {
    const filled = value <= rating;
    stars.append(createElement("span", filled ? "rating-filled" : "rating-empty", filled ? "★" : "☆"));
  }

  return stars;
}
