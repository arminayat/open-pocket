/** The text of a recording a search looks through. */
export interface Searchable {
  id: string;
  title?: string;
  speakers?: string;
  summary?: string;
  notes?: string;
  transcript?: string;
}
/** Where a search found something, the most telling place first. */
const PLACES = ['title', 'speakers', 'summary', 'notes', 'transcript'] as const;
export type Place = typeof PLACES[number];
export interface SearchHit { id: string; place: Place; text: string }
export interface Excerpt {
  before: string;
  match: string;
  after: string;
  /** Position among the text's lines; in a transcript the line that was spoken. */
  line: number;
}

const BEFORE = 36;
const AFTER = 120;

/** Without capitals and accents, so “uber” finds “Über”. */
export function fold(text: string): string {
  const lower = text.toLowerCase();
  return /[^\x00-\x7f]/.test(lower) ? lower.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/ß/g, 'ss') : lower;
}

const wordsOf = (query: string) => [...new Set(fold(query).split(/\s+/).filter(Boolean))];

/** Remembers the folded texts, so every further letter of a search is quick. */
export function createSearch() {
  let known = new Map<string, { text: string; folded: string }>();
  return function search(items: readonly Searchable[], query: string): SearchHit[] {
    const words = wordsOf(query);
    if (!words.length) return [];
    const used = new Map<string, { text: string; folded: string }>();
    const hits = items.flatMap(item => {
      const missing = new Set(words);
      let best: { place: Place; text: string; count: number; rank: number } | null = null;
      PLACES.forEach((place, rank) => {
        const text = item[place];
        if (!text) return;
        const key = `${place} ${item.id}`;
        const before = known.get(key);
        const entry = before && before.text === text ? before : { text, folded: fold(text) };
        used.set(key, entry);
        const count = words.filter(word => entry.folded.includes(word)).length;
        for (const word of words) if (entry.folded.includes(word)) missing.delete(word);
        if (count > (best?.count ?? 0)) best = { place, text, count, rank };
      });
      // Every word has to be somewhere in the recording, but not all in the same place.
      const found = best as { place: Place; text: string; rank: number } | null;
      return found && !missing.size ? [{ id: item.id, place: found.place, text: found.text, rank: found.rank }] : [];
    });
    known = used;
    // The items come newest first, and equal places keep that order.
    return hits.sort((a, b) => a.rank - b.rank).map(({ id, place, text }) => ({ id, place, text }));
  };
}

/** The line that has the most of the searched words, cut around the first of them. */
export function excerpt(text: string, query: string): Excerpt | null {
  const words = wordsOf(query);
  const lines = text.split('\n');
  let line = -1;
  let most = 0;
  lines.forEach((candidate, index) => {
    const folded = fold(candidate);
    const count = words.filter(word => folded.includes(word)).length;
    if (count > most) { most = count; line = index; }
  });
  if (line < 0) return null;
  const whole = lines[line];
  const folded = fold(whole);
  const word = words.find(item => folded.includes(item))!;
  const at = folded.indexOf(word);
  // Folding can change lengths, so both ends are found letter by letter.
  let start = 0;
  let length = 0;
  while (length < at) length += fold(whole[start++]).length;
  let end = start;
  while (length < at + word.length && end < whole.length) length += fold(whole[end++]).length;
  const cut = start > BEFORE ? whole.indexOf(' ', start - BEFORE) + 1 : 0;
  const from = cut > 0 && cut <= start ? cut : start > BEFORE ? start - BEFORE : 0;
  const clean = (part: string) => part.replace(/^#+\s+|^\s*-\s+/, '');
  // A cut never leaves half an emoji behind.
  return { before: from > 0 ? `…${whole.slice(from, start).replace(/^[\udc00-\udfff]/, '')}` : clean(whole.slice(0, start)), match: whole.slice(start, end),
    after: whole.slice(end, end + AFTER).replace(/[\ud800-\udbff]$/, ''), line };
}
