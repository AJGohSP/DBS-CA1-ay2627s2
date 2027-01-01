document.addEventListener("DOMContentLoaded", async () => {
  if (!initSession()) {
    return;
  }

  try {
    const reviewId = getResourceId("reviewId");
    const path = `/api/review/${reviewId}`;
    const { review } = await requestApi(path);

    setReviewProduct(review.productId, review.productName);
    document.getElementById("reviewRating").replaceChildren(createRatingStars(review.rating));
    document.getElementById("reviewDate").textContent = `Last updated: ${new Date(review.updatedAt).toLocaleString()}`;
    document.getElementById("reviewText").textContent = review.reviewText;

    const button = document.getElementById("deleteButton");

    button.addEventListener("click", async () => {
      if (button.disabled) {
        return;
      }

      button.disabled = true;
      hideReviewMessage();

      try {
        await reviewMutation(path, "DELETE");
        returnToReviews("deleted");
      } catch (err) {
        showReviewMessage(err.message);
        button.disabled = false;
      }
    });

    hideReviewMessage();
    document.getElementById("reviewContent").classList.remove("hidden");
  } catch (err) {
    showReviewMessage(err.message);
  }
});
