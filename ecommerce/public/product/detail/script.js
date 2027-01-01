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
    const { product, reviews, ownReviewId } = await requestApi(`/api/product/retrieve/${match[1]}`);
    renderProduct(product, ownReviewId);
    renderReviews(reviews);

    message.className = "message hidden";
    document.getElementById("productContent").classList.remove("hidden");

    // Review cards are created after the product request completes.
    if (/^#review-[1-9]\d*$/.test(window.location.hash)) {
      const card = document.getElementById(window.location.hash.slice(1));

      if (card) {
        card.scrollIntoView({ block: "start", inline: "start" });
        card.focus({ preventScroll: true });
      } else {
        message.textContent = "This review is no longer available.";
        message.className = "message error";
      }
    }
  } catch (err) {
    message.textContent = err.message;
    message.className = "message error";
  }
});

function renderProduct(product, ownReviewId) {
  document.getElementById("productName").textContent = product.name || "Unnamed product";
  document.getElementById("productType").textContent = product.productType || "Unknown type";
  document.getElementById("productDescription").textContent = product.description || "No description available.";
  document.getElementById("productCountry").textContent = product.country || "N/A";
  document.getElementById("productManufacturedOn").textContent = product.manufacturedOn || "N/A";
  document.getElementById("productPrice").textContent = productPrice(product);

  const stock = document.getElementById("productStock");
  stock.textContent = productStock(product);
  stock.className = `product-stock ${product.stockStatus}`;

  const writeReview = document.getElementById("writeReview");

  if (ownReviewId != null) {
    writeReview.href = `#review-${encodeURIComponent(ownReviewId)}`;
    writeReview.textContent = "View your review";
  } else {
    writeReview.href = `/review/create/?productId=${encodeURIComponent(product.id)}`;
    writeReview.textContent = "Write a review";
  }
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
    card.id = `review-${review.id}`;
    card.tabIndex = -1;
    const meta = createElement("div", "review-meta");

    meta.append(
      createElement("strong", "", review.memberUsername || "Member"),
      createRatingStars(review.rating)
    );

    card.append(
      meta,
      createElement("p", "review-date", `Last updated: ${new Date(review.updatedAt).toLocaleString()}`),
      createElement("p", "review-text", review.reviewText)
    );
    if (review.canManageReview) {
      const actions = createElement("div", "review-card-actions");
      const update = createElement("a", "comment-button", "Update");
      const status = createElement("p", "thread-status hidden");
      status.setAttribute("role", "status");

      const remove = commentButton("Delete", async () => {
        if (remove.disabled) {
          return;
        }

        const confirmed = await confirmDeletion(
          "Delete review",
          "This action cannot be undone. All comments and replies on this review will also be permanently deleted."
        );

        if (!confirmed) {
          return;
        }

        remove.disabled = true;
        status.className = "thread-status hidden";

        try {
          await requestApi(`/api/review/${encodeURIComponent(review.id)}`, { method: "DELETE" });

          // Reload the same product so SQL supplies the updated reviews and permissions.
          window.location.replace(window.location.pathname + window.location.search);
        } catch (err) {
          status.textContent = err.message;
          status.className = "thread-status error";

          if (err.status === 404 || err.status === 409 || err.status >= 500 || err.status == null) {
            status.textContent += " Reload the product before trying again.";
          } else {
            remove.disabled = false;
          }
        }
      }, "comment-button comment-danger");

      update.href = `/review/update/?reviewId=${encodeURIComponent(review.id)}`;
      actions.append(update, remove);
      card.append(actions, status);
    }

    card.append(createCommentThread(review));
    list.append(card);
  }
}

function confirmDeletion(title, message) {
  const dialog = document.getElementById("deleteDialog");
  document.getElementById("deleteTitle").textContent = title;
  document.getElementById("deleteDescription").textContent = message;
  document.getElementById("confirmDelete").textContent = title;

  return new Promise((resolve) => {
    dialog.returnValue = "cancel";
    dialog.addEventListener("close", () => {
      resolve(dialog.returnValue === "delete");
    }, { once: true });

    dialog.showModal();
  });
}
