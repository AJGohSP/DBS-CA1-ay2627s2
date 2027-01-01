let latestRequest = 0;
let appliedResult = null;

document.addEventListener("DOMContentLoaded", () => {
  if (!localStorage.getItem("token")) {
    logout();
    return;
  }

  document.getElementById("navUsername").textContent = localStorage.getItem("username") || "Admin";
  document.getElementById("logoutButton").addEventListener("click", logout);

  const form = document.getElementById("filterForm");

  form.elements.groupBy.addEventListener("change", () => updateSortOptions(form));
  form.addEventListener("input", () => updateFilterStatus(form));
  form.addEventListener("change", () => updateFilterStatus(form));
  form.addEventListener("submit", (event) => {
    event.preventDefault();
    loadSummary(form);
  });

  document.getElementById("resetFilters").addEventListener("click", () => {
    form.reset();
    updateSortOptions(form);
    loadSummary(form);
  });

  document.getElementById("exportButton").addEventListener("click", () => {
    if (appliedResult) {
      exportCSV(appliedResult);
    }
  });

  updateSortOptions(form);
  loadSummary(form);
});

function updateSortOptions(form) {
  const itemsMode = form.elements.groupBy.value === "items";
  const sort = form.elements.sortBy;

  for (const option of sort.querySelectorAll("[data-group-only]")) {
    option.disabled = itemsMode;
  }

  if (sort.selectedOptions[0].disabled) {
    sort.value = "value";
  }
}

function getFilterParams(form) {
  const params = new URLSearchParams();

  // Omit empty optional inputs; the API supplies its agreed defaults.
  for (const [key, value] of new FormData(form)) {
    if (value !== "") {
      params.set(key, value);
    }
  }

  return params.toString();
}

function updateFilterStatus(form) {
  const changed = appliedResult !== null && getFilterParams(form) !== appliedResult.params;
  document.getElementById("filterStatus").classList.toggle("hidden", !changed);
}

async function loadSummary(form) {
  const requestId = ++latestRequest;
  const params = getFilterParams(form);

  // Capture the submitted controls, not the controls after the request returns.
  const groupBy = form.elements.groupBy.value;
  const groupLabel = form.elements.groupBy.selectedOptions[0].textContent;
  const resultPanel = document.getElementById("results");
  const exportButton = document.getElementById("exportButton");
  const message = document.getElementById("message");

  appliedResult = null;
  updateFilterStatus(form);
  exportButton.disabled = true;
  resultPanel.classList.add("hidden");
  message.textContent = "Loading sales summary...";
  message.className = "message";

  try {
    const { summary } = await requestApi(`/api/admin/sales-order-summary?${params}`);

    // Only the newest submitted request may update the dashboard.
    if (requestId !== latestRequest) {
      return;
    }

    if (!summary || !Array.isArray(summary.rows)) {
      throw new Error("Invalid sales summary response.");
    }

    const columns = getColumns(groupBy, groupLabel, summary);

    renderSummary(summary);
    renderTable(summary.rows, columns);
    document.getElementById("resultHeading").textContent =
      groupBy === "items" ? "Individual items" : `Results by ${groupLabel.toLowerCase()}`;

    appliedResult = { groupBy, rows: summary.rows, columns, params };
    updateFilterStatus(form);
    exportButton.disabled = false;
    resultPanel.classList.remove("hidden");
    message.className = "message hidden";
  } catch (err) {
    if (requestId !== latestRequest) {
      return;
    }

    message.textContent = err.message;
    message.className = "message error";

    if (err.status === 403) {
      form.classList.add("hidden");
    }
  }
}
