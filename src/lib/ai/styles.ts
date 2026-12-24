/** How a summary is written. `instructions` is what the AI provider reads. */
export interface SummaryStyle { id: string; name: string; instructions: string }
/** The style new summaries use, and the ones the person wrote. */
export interface SummaryStyles { selected: string; own: SummaryStyle[] }

export const MAX_STYLES = 20;
export const MAX_STYLE_NAME = 40;
export const MAX_STYLE_INSTRUCTIONS = 4000;

export const BUILT_IN_STYLES: readonly (SummaryStyle & { note: string })[] = [
  { id: 'standard', name: 'Standard', note: 'An overview and the key points. Long recordings get more detail.', instructions: '' },
  { id: 'detailed', name: 'Detailed', note: 'Everything that matters, topic by topic.',
    instructions: `Start with a short paragraph with the gist. Then go through the recording topic by topic, in order: a "## " heading for each topic, followed by "- " points with the facts, numbers, names, reasons and examples that were mentioned. Someone who wasn't there should be able to follow it without the transcript. Cover the whole recording, its end as thoroughly as its beginning.` },
  { id: 'meeting', name: 'Meeting', note: 'Topics, decisions and open questions.',
    instructions: `Write the minutes of a meeting. Start with one or two sentences on what it was about and who took part, if that is clear. Then a "## " heading for each topic, with "- " points on what was said and by whom when it matters. Then "## Decisions" with what was agreed, and "## Open questions" with what wasn't settled. Translate those two headings into the language of the transcript, and leave one out when there is nothing for it.` },
  { id: 'brief', name: 'Brief', note: 'Two or three sentences.', instructions: 'Write two or three sentences and no list.' },
];
export const DEFAULT_STYLES: SummaryStyles = { selected: 'standard', own: [] };

/** More room the more was said: a two-hour meeting squeezed into five points helps nobody. */
function standardInstructions(words: number): string {
  if (words < 150) return 'Write one or two sentences.';
  if (words < 1500) return 'Write one short paragraph with the gist, then three to six key points as lines starting with "- ".';
  if (words < 6000) return 'Write one short paragraph with the gist, then the key points as lines starting with "- ", eight to fifteen of them. If there are clearly separate topics, put the points under a "## " heading for each topic.';
  return `Write one paragraph with the gist. Then a "## " heading for each topic, in the order of the recording, with three to eight points as lines starting with "- ". Name the facts, numbers, names and reasons that were mentioned. Cover the whole recording, its end as thoroughly as its beginning.`;
}

export function styleInstructions(style: SummaryStyle, transcript: string): string {
  return style.id === 'standard' ? standardInstructions(transcript.split(/\s+/).length) : style.instructions;
}

export function validStyle(value: unknown): value is SummaryStyle {
  const { id, name, instructions } = value && typeof value === 'object' ? value as Partial<SummaryStyle> : {};
  return typeof id === 'string' && /^own-[\w-]{1,60}$/.test(id) && typeof name === 'string' && Boolean(name.trim()) && name.length <= MAX_STYLE_NAME
    && typeof instructions === 'string' && Boolean(instructions.trim()) && instructions.length <= MAX_STYLE_INSTRUCTIONS;
}

export function parseStyles(value: unknown): SummaryStyles {
  const { selected, own } = value && typeof value === 'object' ? value as Partial<SummaryStyles> : {};
  const styles = (Array.isArray(own) ? own : []).filter(validStyle).slice(0, MAX_STYLES)
    .map(({ id, name, instructions }) => ({ id, name, instructions }));
  return { selected: allStyles(styles).some(style => style.id === selected) ? selected! : DEFAULT_STYLES.selected, own: styles };
}

export const allStyles = (own: readonly SummaryStyle[]): SummaryStyle[] => [...BUILT_IN_STYLES, ...own];

/** The style with an ID, or the standard one when it was deleted meanwhile. */
export const styleById = (styles: SummaryStyles, id = styles.selected): SummaryStyle =>
  allStyles(styles.own).find(style => style.id === id) ?? BUILT_IN_STYLES[0];
