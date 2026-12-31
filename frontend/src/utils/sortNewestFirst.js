const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
const MONTH_DATE = /\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(?:(\d{1,2}),?\s+)?((?:19|20)\d{2})\b/i;
const YEAR = /\b(?:19|20)\d{2}\b/;

// Start date of text such as "Oct 2025 – Dec 2025", "Aug 15, 2025" or "2024".
// Items without a date count as newest, so something just added shows first.
const startTime = (text) => {
  const match = MONTH_DATE.exec(text || '');
  if (match) {
    return Date.UTC(Number(match[3]), MONTHS.indexOf(match[1].toLowerCase()), Number(match[2] || 1));
  }
  const year = YEAR.exec(text || '');
  return year ? Date.UTC(Number(year[0]), 0, 1) : Infinity;
};

// Projects have no date field; their description starts with one ("1. Nov 2026 – Present ...").
const firstPoint = (description) => (description || '').replace(/^\s*1\.\s*/, '').split(/\d+\.\s/)[0];

const itemTime = (item) => startTime(item.date || item.duration || firstPoint(item.description));

const sortNewestFirst = (items) =>
  [...items].sort((a, b) => (itemTime(b) - itemTime(a)) || (b.id - a.id));

export default sortNewestFirst;
