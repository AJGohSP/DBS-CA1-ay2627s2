document.addEventListener("DOMContentLoaded", async () => {
  if (!initSession()) {
    return;
  }

  try {
    const productId = getResourceId("productId");
    const { product } = await requestApi(`/api/product/retrieve/${productId}`);

    setReviewProduct(product.id, product.name);
    document.getElementById("backLink").href = productUrl(product.id);
    document.getElementById("backLink").textContent = "← Product details";
    document.getElementById("cancelLink").href = productUrl(product.id);

    renderRatingInput();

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
        await reviewMutation("/api/review", "POST", {
          productId: product.id,
          ...getReviewFormValues()
        });

        returnToReviews("created");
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
