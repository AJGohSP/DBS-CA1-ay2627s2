document.addEventListener("DOMContentLoaded", () => {
  if (!localStorage.getItem("token") || Number(localStorage.getItem("role")) !== 1) {
    logout();
    return;
  }
  document.getElementById("navUsername").textContent = localStorage.getItem("username") || "Admin";
  loadSummary();
});

async function loadSummary() {
  const button = document.getElementById("refreshSummary");
  if (button.disabled) return;
  const token = localStorage.getItem("token");
  if (!token) {
    logout();
    return;
  }
  const message = document.getElementById("message");
  const table = document.getElementById("summaryTable");
  button.disabled = true;
  button.textContent = "Loading...";
  table.setAttribute("aria-busy", "true");
  message.textContent = "";
  message.className = "message hidden";
  showTableState("Loading completed sales...", "Loading...");
  try {
    const response = await fetch("/api/admin/dashboard/salesOrderSummary", {
      headers: { Authorization: `Bearer ${token}` },
      signal: AbortSignal.timeout(15000),
    });
    // Existing middleware uses 401 for missing tokens, 403 for invalid/expired
    // tokens or non-admins. Require a fresh login in each case.
    if (response.status === 401 || response.status === 403) {
      logout();
      return;
    }
    if (!response.ok) throw new Error("Summary request failed.");
    const result = await response.json();
    if (!result.success || !Array.isArray(result.data)) {
      throw new Error("Invalid summary response.");
    }
    renderTable(result.data);
  } catch (err) {
    // Do not expose server internals or retain stale results after a failed load.
    showTableState("Sales summary unavailable. Use Refresh to try again.", "Could not load data");
    message.textContent = "Unable to load the sales summary. Please try again.";
    message.className = "message error";
  } finally {
    button.disabled = false;
    button.textContent = "Refresh";
    table.setAttribute("aria-busy", "false");
  }
}

function renderTable(rows) {
  if (rows.length === 0) {
    showTableState("No completed sales to display.", "0 products");
    return;
  }
  // Build off-screen so a malformed row cannot leave a partial report visible.
  const fragment = document.createDocumentFragment();
  rows.forEach((row) => {
    const tr = document.createElement("tr");
    const values = [
      row.productName ?? "Unnamed product",
      formatNumeric(row.totalQuantitySold, false),
      formatNumeric(row.totalSalesValue, true),
    ];
    values.forEach((value) => {
      const td = document.createElement("td");
      td.textContent = value;
      tr.appendChild(td);
    });
    fragment.appendChild(tr);
  });
  document.getElementById("summaryTableBody").replaceChildren(fragment);
  document.getElementById("resultCount").textContent = `${rows.length} product${rows.length === 1 ? "" : "s"}`;
}

function formatNumeric(value, currency) {
  // Validate PostgreSQL NUMERIC strings, then format them only for display.
  if ((typeof value !== "string" && typeof value !== "number") || String(value).trim() === "") {
    throw new Error("Missing numeric value.");
  }
  const number = Number(value);
  if (!Number.isFinite(number)) throw new Error("Invalid numeric value.");
  const formatted = new Intl.NumberFormat("en-SG", {
    minimumFractionDigits: currency ? 2 : 0,
    maximumFractionDigits: currency ? 2 : 20,
  }).format(value);
  return currency ? `S$${formatted}` : formatted;
}

function showTableState(text, count) {
  const tr = document.createElement("tr");
  const td = document.createElement("td");
  td.colSpan = 3;
  td.className = "table-placeholder";
  td.textContent = text;
  tr.appendChild(td);
  document.getElementById("summaryTableBody").replaceChildren(tr);
  document.getElementById("resultCount").textContent = count;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
