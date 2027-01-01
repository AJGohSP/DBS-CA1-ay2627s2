// Column definitions are shared by table rendering and CSV export.
// Each column has a response key, heading and optional presentation type.
const groupedMetrics = [
  ["orderCount", "Orders", "number"],
  ["memberCount", "Members", "number"],
  ["itemCount", "Items", "number"],
  ["totalQuantity", "Quantity", "number"],
  ["totalValue", "Est. value (SGD)", "money"],
  ["totalCompletedValue", "Est. completed value (SGD)", "money"],
  ["avgValue", "Avg. value per order (SGD)", "money"],
  ["latestDatetime", "Latest order", "datetime"]
];

const qualityColumns = [
  ["unknownMemberOrderCount", "Unknown member orders", "number"],
  ["unknownStatusOrderCount", "Unknown status orders", "number"],
  ["invalidQuantityCount", "Invalid quantities", "number"],
  ["invalidItemCount", "Invalid item values", "number"],
  ["invalidCompletedItemCount", "Invalid completed item values", "number"]
];

const itemColumns = [
  ["itemId", "Item ID", "number"],
  ["orderId", "Order ID", "number"],
  ["datetime", "Order date", "datetime"],
  ["status", "Order status"],
  ["memberId", "Member ID", "number"],
  ["username", "Member"],
  ["gender", "Gender"],
  ["ageGroup", "Age group"],
  ["productId", "Product ID", "number"],
  ["name", "Product"],
  ["type", "Product type"],
  ["quantity", "Quantity", "number"],
  ["price", "Current price (SGD)", "money"],
  ["value", "Est. value (SGD)", "money"],
  ["quantityIsValid", "Quantity valid", "boolean"],
  ["priceIsValid", "Price valid", "boolean"],
  ["valueIsValid", "Value valid", "boolean"]
];

const summaryMetrics = [
  ["orderCount", "Orders with matching items", "number"],
  ["memberCount", "Known members", "number"],
  ["itemCount", "Matching items", "number"],
  ["totalQuantity", "Total quantity", "number"],
  ["totalValue", "Estimated selected value", "money"],
  ["totalCompletedValue", "Estimated completed value", "money"],
  ["avgValue", "Average selected value per order", "money"]
];

const qualityMessages = [
  ["unknownMemberOrderCount", "Orders with matching items and an unknown member"],
  ["unknownStatusOrderCount", "Orders with matching items and an unknown status"],
  ["invalidQuantityCount", "Items with invalid quantities (total quantity unavailable)"],
  ["invalidItemCount", "Items with invalid values (selected value and average unavailable)"],
  ["invalidCompletedItemCount", "Completed items with invalid values (completed value unavailable)"]
];

const moneyFormat = new Intl.NumberFormat("en-SG", {
  minimumFractionDigits: 2,
  maximumFractionDigits: 2
});

function getColumns(groupBy, groupLabel, summary) {
  if (groupBy === "items") {
    return itemColumns;
  }

  const columns = [];

  if (groupBy === "product" || groupBy === "member") {
    columns.push(["groupKey", `${groupLabel} ID`, "number"]);
  }

  columns.push(["groupLabel", groupLabel], ...groupedMetrics);

  // Only show diagnostics that are relevant to the applied result.
  // SQL has already counted these independently of the groups.
  for (const column of qualityColumns) {
    if (summary[column[0]] !== "0") {
      columns.push(column);
    }
  }

  return columns;
}

function displayValue(value, type) {
  if (value == null) {
    return type === "money" || type === "number" ? "Unavailable" : "Unknown";
  }

  if (type === "money" && /^-?\d+(\.\d+)?$/.test(value)) {
    // Pass the exact decimal string to the formatter, never Number(value).
    return `S$${moneyFormat.format(value)}`;
  }

  if (type === "datetime") {
    // Legacy timestamps have no time zone; preserve the provided calendar time.
    return value.replace("T", " ");
  }

  if (type === "boolean") {
    return value ? "Yes" : "No";
  }

  return String(value);
}

function renderSummary(summary) {
  const cards = document.getElementById("statCards");
  cards.replaceChildren();

  for (const [key, heading, type] of summaryMetrics) {
    const card = createElement("div", "stat-card");
    card.append(
      createElement("div", "stat-label", heading),
      createElement("div", "stat-value", displayValue(summary[key], type))
    );
    cards.append(card);
  }

  // Empty order headers explain the scope of item-based metrics; they are
  // counted before the product type filter and are not invalid item values.
  const emptyOrderNote = document.getElementById("emptyOrderNote");
  emptyOrderNote.textContent = `Orders without items: ${summary.emptyOrderCount} (excluded from item-based results; counted before product type filtering).`;
  emptyOrderNote.classList.toggle("hidden", summary.emptyOrderCount === "0");

  const list = document.getElementById("qualityList");
  list.replaceChildren();

  for (const [key, label] of qualityMessages) {
    if (summary[key] !== "0") {
      list.append(createElement("li", "", `${label}: ${summary[key]}`));
    }
  }

  document.getElementById("dataQuality").classList.toggle("hidden", list.childElementCount === 0);
}

function renderTable(rows, columns) {
  const head = document.getElementById("summaryTableHead");
  const body = document.getElementById("summaryTableBody");

  head.replaceChildren();
  body.replaceChildren();

  for (const [key, heading, type] of columns) {
    const th = createElement("th", type === "number" || type === "money" ? "numeric" : "", heading);
    th.scope = "col";
    th.dataset.field = key;
    head.append(th);
  }

  // The database has already filtered, aggregated and sorted the rows.
  for (const row of rows) {
    const tr = createElement("tr");

    for (const [key, , type] of columns) {
      const td = createElement(
        "td",
        type === "number" || type === "money" ? "numeric" : "",
        displayValue(row[key], type)
      );
      td.dataset.field = key;
      tr.append(td);
    }

    body.append(tr);
  }

  if (rows.length === 0) {
    const tr = createElement("tr");
    const td = createElement("td", "table-placeholder", "No matching items.");
    td.colSpan = columns.length;
    tr.append(td);
    body.append(tr);
  }

  document.getElementById("resultCount").textContent = `${rows.length} result row${rows.length === 1 ? "" : "s"}`;
}
