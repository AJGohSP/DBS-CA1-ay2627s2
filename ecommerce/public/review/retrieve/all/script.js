document.addEventListener("DOMContentLoaded", async () => {
  if (!initSession()) {
    return;
  }

  try {
    const { reviews } = await requestApi("/api/review");
    renderReviews(reviews);

    const status = new URLSearchParams(window.location.search).get("status");

    switch (status) {
      case "created":
        showReviewMessage("Review created successfully.", "success");
        break;
      case "updated":
        showReviewMessage("Review updated successfully.", "success");
        break;
      case "deleted":
        showReviewMessage("Review deleted successfully.", "success");
        break;
      default:
        hideReviewMessage();
    }

    if (status !== null) {
      history.replaceState(null, "", "/review/retrieve/all/");
    }
  } catch (err) {
    showReviewMessage(err.message);
  }
});

function renderReviews(reviews) {
  const list = document.getElementById("reviewList");
  list.replaceChildren();

  if (reviews.length === 0) {
    const empty = createElement("section", "review-panel empty-reviews");
    const browse = createElement("a", "btn-review", "Browse products");
    browse.href = "/product/retrieve/";

    empty.append(
      createElement("h2", "", "You have no reviews yet"),
      createElement("p", "", "Choose a product you have purchased to write a review."),
      browse
    );

    list.append(empty);
    return;
  }

  for (const review of reviews) {
    const card = createElement("article", "review-panel");
    const header = createElement("div", "review-meta");
    const product = createElement("a", "product-link", review.productName || "Unnamed product");
    product.href = productUrl(review.productId);

    const title = createElement("h2", "");
    title.append(product);

    header.append(title, createRatingStars(review.rating));

    const actions = createElement("div", "review-actions");
    const discussion = createElement("a", "btn-review", "View discussion");
    const update = createElement("a", "btn-review", "Update");
    const remove = createElement("a", "btn-danger", "Delete");

    discussion.href = `${productUrl(review.productId)}#review-${encodeURIComponent(review.id)}`;
    update.href = `/review/update/?reviewId=${encodeURIComponent(review.id)}`;
    remove.href = `/review/delete/?reviewId=${encodeURIComponent(review.id)}`;
    actions.append(discussion, update, remove);

    card.append(
      header,
      createElement("p", "review-date", `Review #${review.id} · Last updated: ${new Date(review.updatedAt).toLocaleString()}`),
      createElement("p", "review-text", review.reviewText),
      actions
    );

    list.append(card);
  }
}
