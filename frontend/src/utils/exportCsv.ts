/**
 * Trigger a client-side CSV download for an array of flat record objects.
 */
export function exportRecordsToCsv(
  filename: string,
  rows: Array<Record<string, unknown>>
): void {
  if (!rows.length) return;
  const headerSet = new Set<string>();
  for (const row of rows) {
    Object.keys(row).forEach((k) => headerSet.add(k));
  }
  const headers = Array.from(headerSet);

  const escapeCell = (value: unknown): string => {
    if (value === null || value === undefined) return "";
    const raw = Array.isArray(value)
      ? value.join("; ")
      : typeof value === "object"
      ? JSON.stringify(value)
      : String(value);
    const cleaned = raw.replace(/\r?\n/g, " ");
    if (/[",]/.test(cleaned)) {
      return `"${cleaned.replace(/"/g, '""')}"`;
    }
    return cleaned;
  };

  const lines = [
    headers.map(escapeCell).join(","),
    ...rows.map((row) => headers.map((h) => escapeCell(row[h])).join(",")),
  ];

  const blob = new Blob([lines.join("\n")], { type: "text/csv;charset=utf-8;" });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(url);
}
