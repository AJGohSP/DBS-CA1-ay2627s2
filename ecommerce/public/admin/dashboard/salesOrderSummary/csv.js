// Quote CSV fields and escape quotation marks; protect spreadsheet users
// from formula-like text without altering genuine decimal values.
function csvField(value, type) {
  if (value == null) {
    return '""';
  }

  let text = String(value);
  const numeric = (type === "number" || type === "money") && /^-?\d+(\.\d+)?$/.test(text);

  if (!numeric && /^(\s*[=+\-@]|[\t\r\n])/.test(text)) {
    text = "'" + text;
  }

  return '"' + text.replace(/"/g, '""') + '"';
}

function buildCSV(rows, columns) {
  const header = columns.map(([, heading]) => csvField(heading)).join(",");
  const lines = rows.map(row =>
    columns.map(([key, , type]) => csvField(row[key], type)).join(",")
  );

  return [header, ...lines].join("\r\n") + "\r\n";
}

function exportCSV({ groupBy, rows, columns }) {
  // Export the applied response, not live controls or formatted DOM cells.
  const csv = buildCSV(rows, columns);
  const blob = new Blob([csv], { type: "text/csv;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");

  link.href = url;
  link.download = `sales-order-summary-${groupBy}.csv`;
  document.body.append(link);
  link.click();
  link.remove();

  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
