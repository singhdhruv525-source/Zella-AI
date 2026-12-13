// The pure part of the Zella Voice data table: how many pages, which page numbers to show, and the sort cycle.

export function pageCount(total, pageSize) {
  if (!(total > 0) || !(pageSize > 0)) return 0;
  return Math.ceil(total / pageSize);
}

// Up to `width` page numbers around `page`, kept inside 1..count.
export function pageWindow(page, count, width = 5) {
  if (!(count > 0)) return [];
  const size = Math.min(width, count);
  const current = Math.min(Math.max(page, 1), count);
  const start = Math.min(Math.max(current - Math.floor(size / 2), 1), count - size + 1);
  return Array.from({ length: size }, (_, i) => start + i);
}

// Clicking a column sorts ascending, then descending, then not at all. Another column starts ascending.
export function nextSort(current, column) {
  if (!current || current.column !== column) return { column, dir: "asc" };
  if (current.dir === "asc") return { column, dir: "desc" };
  return null;
}
