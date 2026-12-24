/** Something to do that was mentioned in a recording. */
export interface Todo { text: string; /** `YYYY-MM-DD` */ due: string | null }

/** `To-dos:` as the app asks for it; `Action items:` in summaries written before. */
const HEADING = /^[#*\s]*(?:to-?dos?|action items)[*\s]*:?[*\s]*$/i;
const ITEM = /^\s*[-*•]\s+(?:\[[ xX]?\]\s*)?(.+)$/;
const DUE = /\s*\[(\d{4}-\d{2}-\d{2})\]\s*\.?$/;

function realDate(text: string): boolean {
  const date = new Date(`${text}T00:00:00.000Z`);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === text;
}

/** Splits a summary into its text and the to-dos at its end. */
export function splitTodos(summary: string): { body: string; todos: Todo[] } {
  const lines = summary.split('\n');
  const heading = lines.findLastIndex(line => HEADING.test(line));
  if (heading < 0) return { body: summary, todos: [] };
  const todos: Todo[] = [];
  let end = heading + 1;
  for (; end < lines.length; end++) {
    if (!lines[end].trim()) continue;
    const item = ITEM.exec(lines[end]);
    if (!item) break;
    const due = DUE.exec(item[1]);
    todos.push({ text: item[1].slice(0, due?.index).trim(), due: due && realDate(due[1]) ? due[1] : null });
  }
  if (!todos.length) return { body: summary, todos: [] };
  return { body: [...lines.slice(0, heading), ...lines.slice(end)].join('\n').trim(), todos: todos.filter(todo => todo.text) };
}

/** Without Markdown's signs, for a message, a search result and everywhere else that shows plain text. */
export const plainSummary = (text: string): string =>
  text.replace(/^#+\s+/gm, '').replace(/\*\*(.+?)\*\*|__(.+?)__/g, '$1$2').trim();

/** `Today`, `Tomorrow` or `Fri 26 Dec`, with the year when it isn't this one. */
export function dueDay(due: string, now = new Date()): string {
  const [year, month, day] = due.split('-').map(Number);
  const days = Math.round((Date.UTC(year, month - 1, day) - Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())) / 86_400_000);
  if (days === 0) return 'Today';
  if (days === 1) return 'Tomorrow';
  return new Date(year, month - 1, day).toLocaleDateString([], { weekday: 'short', day: 'numeric', month: 'short',
    ...(year === now.getFullYear() ? {} : { year: 'numeric' }) });
}
