function commentButton(text, onClick, className = "comment-button comment-action") {
  const button = createElement("button", className, text);
  button.type = "button";
  button.addEventListener("click", onClick);
  return button;
}

function createCommentThread(review) {
  const path = `/api/review/${encodeURIComponent(review.id)}/comments`;
  const thread = createElement("section", "comment-thread");
  const heading = createElement("div", "comment-thread-heading");
  const title = createElement("h3", "", "Comments");
  const list = createElement("div", "comment-list");
  const rootSlot = createElement("div", "comment-form-slot");
  const status = createElement("p", "thread-status hidden");
  status.setAttribute("role", "status");
  status.tabIndex = -1;

  // Each thread owns its own form and request state.
  let activeForm = null;
  let busy = false;
  let needsRefresh = false;
  let reviewMissing = false;

  const refreshButton = commentButton("Refresh comments", async () => {
    if (busy) {
      return;
    }

    if (reviewMissing) {
      window.location.reload();
      return;
    }

    busy = true;
    updateControls();
    try {
      await refreshComments();
    } finally {
      busy = false;
      updateControls();
      status.focus({ preventScroll: !status.classList.contains("error") });
    }
  }, "comment-button hidden");

  heading.append(title);

  if (review.canCreateTopLevelComment) {
    const add = commentButton("Add comment", () => openForm(null, rootSlot, add));
    heading.append(add);
  }

  thread.append(heading, status, refreshButton, list, rootSlot);

  function showMessage(message, isError = false) {
    status.textContent = message;
    status.className = message
      ? `thread-status ${isError ? "error" : "success"}`
      : "thread-status hidden";
  }

  function updateControls() {
    for (const button of thread.querySelectorAll(".comment-action")) {
      button.disabled = busy || needsRefresh || activeForm !== null;
    }

    refreshButton.disabled = busy;

    if (activeForm) {
      activeForm.querySelector("textarea").readOnly = busy;
      activeForm.querySelector('[type="submit"]').disabled = busy || needsRefresh;
      activeForm.querySelector('[type="button"]').disabled = busy;
    }
  }

  function closeForm() {
    if (activeForm) {
      activeForm.remove();
      activeForm = null;
    }
  }

  function renderComments(comments) {
    closeForm();
    list.replaceChildren();

    if (comments.length === 0) {
      list.append(createElement("p", "comment-empty", "No comments yet."));
      return;
    }

    // PostgreSQL already supplies the depth-first traversal and permissions.
    // Depth only controls visual indentation; no client-side tree reconstruction.
    for (const comment of comments) {
      const item = createElement("article", "comment-item");
      item.style.setProperty("--comment-depth", comment.depth);

      const guides = createElement("div", "comment-guides");
      guides.setAttribute("aria-hidden", "true");

      for (let level = 0; level < comment.depth; level++) {
        guides.append(createElement("span", "comment-guide"));
      }

      item.append(guides);

      if (comment.isDeleted) {
        item.append(createElement("p", "comment-deleted", "[Deleted comment]"));
      } else {
        const meta = createElement("div", "comment-meta");
        meta.append(
          createElement("strong", "", comment.username || "Member"),
          createElement("span", "comment-date", new Date(comment.createdAt).toLocaleString())
        );

        item.append(meta, createElement("p", "comment-text", comment.commentText));

        const actions = createElement("div", "comment-actions");
        const replySlot = createElement("div", "comment-form-slot");

        if (comment.canReply) {
          const reply = commentButton("Reply", () => openForm(comment.id, replySlot, reply));
          actions.append(reply);
        }

        if (comment.canDelete) {
          const remove = commentButton("Delete", async () => {
            if (busy || needsRefresh || activeForm) {
              return;
            }

            const confirmed = await confirmDeletion(
              "Delete comment",
              "Your comment will be removed. Existing replies will be preserved."
            );

            if (confirmed) {
              await mutate(`/api/comment/${encodeURIComponent(comment.id)}`, { method: "DELETE" });
            }
          }, "comment-button comment-action comment-danger");

          actions.append(remove);
        }

        if (actions.childElementCount > 0) {
          item.append(actions);
        }

        item.append(replySlot);
      }

      list.append(item);
    }
  }

  function openForm(parentCommentId, slot, trigger) {
    if (busy || needsRefresh || activeForm) {
      return;
    }

    const form = createElement("form", "comment-form");
    const textarea = createElement("textarea", "comment-input");
    const label = parentCommentId === null ? "Write a comment" : "Write a reply";
    textarea.setAttribute("aria-label", label);
    textarea.placeholder = label;
    textarea.name = "commentText";
    textarea.rows = 3;
    textarea.required = true;

    const buttons = createElement("div", "comment-actions");
    const submit = createElement("button", "comment-button comment-primary",
      parentCommentId === null ? "Post comment" : "Post reply");
    submit.type = "submit";

    const cancel = commentButton("Cancel", () => {
      closeForm();
      updateControls();
      trigger.focus();
    }, "comment-button");

    buttons.append(submit, cancel);
    form.append(textarea, buttons);
    form.addEventListener("submit", async (event) => {
      event.preventDefault();

      if (busy || needsRefresh) {
        return;
      }

      await mutate(path, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commentText: textarea.value,
          parentCommentId
        })
      });
    });

    activeForm = form;
    slot.append(form);
    showMessage("");
    updateControls();
    textarea.focus();
  }

  function requireRefresh(message, missing = false) {
    needsRefresh = true;
    reviewMissing = missing;
    refreshButton.textContent = missing ? "Reload product" : "Refresh comments";
    refreshButton.classList.remove("hidden");
    showMessage(message, true);
  }

  async function refreshComments(message) {
    try {
      const { comments } = await requestApi(path);
      renderComments(comments);
      needsRefresh = false;
      reviewMissing = false;
      refreshButton.classList.add("hidden");
      showMessage(message || "Comments refreshed.");
    } catch (err) {
      const prefix = message ? message + " " : "";

      if (err.status === 404) {
        requireRefresh(prefix + "This review no longer exists. Reload the product.", true);
      } else {
        requireRefresh(`${prefix}Unable to refresh the thread: ${err.message}`);
      }
    }
  }

  async function mutate(url, options) {
    if (busy || needsRefresh) {
      return;
    }

    busy = true;
    showMessage("");
    updateControls();

    try {
      let result;

      try {
        result = await requestApi(url, options);
      } catch (err) {
        // A stale target or an uncertain network/server failure needs a fresh
        // read before retrying. Keep the draft available for the user.
        if (err.status === 404 || err.status === 409 || err.status >= 500 || err.status == null) {
          requireRefresh(`${err.message} Refresh comments before trying again.`);
        } else {
          showMessage(err.message, true);
        }
        return;
      }

      // Mutation succeeded; do not allow the same draft to be submitted twice
      // if the subsequent read fails.
      closeForm();

      const message = options.method === "POST"
        ? "Comment posted."
        : result.deletionOutcome === "tombstoned"
          ? "Comment removed. Existing replies are preserved."
          : "Comment deleted.";

      await refreshComments(message);
    } finally {
      busy = false;
      updateControls();
      status.focus({ preventScroll: !status.classList.contains("error") });
    }
  }

  renderComments(review.comments);
  return thread;
}
