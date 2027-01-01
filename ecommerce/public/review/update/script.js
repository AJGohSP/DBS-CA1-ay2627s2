document.addEventListener("DOMContentLoaded", async () => {
  if (!initSession()) {
    return;
  }

  try {
    const reviewId = getResourceId("reviewId");
    const path = `/api/review/${reviewId}`;
    const { review } = await requestApi(path);

    setReviewProduct(review.productId, review.productName);
    document.getElementById("rating").value = review.rating;
    document.getElementById("reviewText").value = review.reviewText;

    const form = document.getElementById("reviewForm");

    form.addEventListener("submit", async (event) => {
      event.preventDefault();

      const button = document.getElementById("submitButton");

      if (button.disabled) {
        return;
      }

      button.disabled = true;
      hideReviewMessage();

      try {
        await reviewMutation(path, "PUT", getReviewFormValues());
        returnToReviews("updated");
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
