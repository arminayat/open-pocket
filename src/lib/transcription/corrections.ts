import { UNSPACED } from './lines';

/** A word or name the person corrected and wants corrected in new transcripts too. */
export interface Correction { wrong: string; right: string }
/** As kept and synced: a removed correction stays as `right: null`, so other devices remove it as well. */
export interface StoredCorrection { wrong: string; right: string | null; updatedAt: string }

export const MAX_CORRECTIONS = 500;
const MAX_LENGTH = 80;

/** The newest decision about each word wins, whichever device it was made on. */
export function mergeCorrections(known: readonly StoredCorrection[], found: readonly StoredCorrection[]): StoredCorrection[] {
  const newest = new Map<string, StoredCorrection>();
  for (const item of [...known, ...found]) {
    const word = item.wrong.toLowerCase();
    const current = newest.get(word);
    if (!current || item.updatedAt > current.updatedAt) newest.set(word, item);
  }
  return [...newest.values()].sort((a, b) => b.updatedAt.localeCompare(a.updatedAt) || a.wrong.localeCompare(b.wrong)).slice(0, MAX_CORRECTIONS);
}

export const activeCorrections = (stored: readonly StoredCorrection[]): Correction[] =>
  stored.flatMap(({ wrong, right }) => right === null ? [] : [{ wrong, right }]);

export function validCorrection(wrong: string, right: string): boolean {
  return Boolean(wrong.trim()) && wrong.length <= MAX_LENGTH && right.length <= MAX_LENGTH && wrong !== right && !/[\r\n]/.test(wrong + right);
}

/** What is no letter or digit from 0x100 on. */
const SEPARATORS = [
  // The punctuation of Greek, Armenian, Hebrew and Arabic.
  /[\u037e\u0387\u055a-\u055f\u0589\u058a\u05be\u05c0\u05c3\u05f3\u05f4\u0606-\u060d\u061b-\u061f\u066a-\u066d\u06d4]/,
  // Of the Indian scripts, Thai, Tibetan, Burmese, Amharic and Khmer.
  /[\u0964\u0965\u0e4f\u0e5a\u0e5b\u0f01-\u0f14\u104a-\u104f\u1360-\u1368\u17d4-\u17d6\u17d8-\u17da]/,
  // Signs, symbols, emoji (0xd800 to 0xdfff) and the punctuation of Chinese and Japanese.
  /[\u2000-\u200b\u200e-\u2bff\u2e00-\u2e7f\u3000-\u3004\u3008-\u303f\u30a0\u30fb\ud800-\udfff\ufe00-\ufe19\ufe30-\ufe6b\ufeff\uff00-\uff0f\uff1a-\uff20\uff3b-\uff40\uff5b-\uff65]/,
];
/** Letters and digits of any script. Hermes has no Unicode property classes, so case and code ranges decide. */
function wordCharacter(character: string | undefined): boolean {
  if (!character) return false;
  if (character.toLowerCase() !== character.toUpperCase() || /[0-9ªº²³¹¼½¾]/.test(character)) return true;
  return character.charCodeAt(0) >= 0x100 && !SEPARATORS.some(separator => separator.test(character));
}
/** What belongs to the character before it although the script puts no spaces between words, such as Thai vowels and tones. */
const MARK = /^(?:[\u0300-\u036f\u0e31\u0e33-\u0e3a\u0e47-\u0e4e\u200c\u200d\u20d0-\u20f0\u3099\u309a\ufe00-\ufe0f\udb40]|\ud83c[\udffb-\udfff])/;
const isMark = (text: string, at: number) => MARK.test(text.slice(at, at + 2));
/** Every letter stays in its place: `İ` is the only one that would get longer. Greek has two small sigmas. */
function lower(text: string): string {
  // Looking first keeps counting quick while someone types: every text of the library is read for every letter.
  const small = (text.includes('İ') ? text.replace(/İ/g, 'i') : text).toLowerCase();
  return small.includes('ς') ? small.replace(/ς/g, 'σ') : small;
}

/** Whether a match may start or end between the two positions: next to it is no letter, or the script puts no spaces between words. */
const isEdge = (text: string, inside: number, outside: number) =>
  // Without the marks that belong to its last letter it is another word.
  !isMark(text, Math.max(inside, outside))
    && (UNSPACED.test(text[inside]) || !wordCharacter(text[inside]) || !wordCharacter(text[outside]));
const longest = (limit: number, fits: (size: number) => boolean) => {
  for (let size = limit; size > 0; size -= 1) if (fits(size)) return size;
  return 0;
};

/**
 * Replaces whole words only, whatever their capitals: `Katrin’s` changes, `Katrineholm` doesn’t. What already stands
 * beside a wrong word isn’t written twice: with “Jon” corrected to “John Smith”, “Jon Smith” becomes “John Smith” too.
 */
export function replaceWord(text: string, wrong: string, right: string): { text: string; count: number } {
  const needle = lower(wrong.trim());
  const target = lower(right);
  const haystack = lower(text);
  if (!needle) return { text, count: 0 };
  let result = '';
  let from = 0;
  let count = 0;
  for (let at = haystack.indexOf(needle); at >= 0; at = haystack.indexOf(needle, at + 1)) {
    if (at < from) continue;
    let start = at;
    let end = at + needle.length;
    if (!isEdge(text, start, start - 1) || !isEdge(text, end - 1, end)) continue;
    const after = longest(target.length - 1, size => haystack.startsWith(target.slice(-size), end) && isEdge(text, end + size - 1, end + size));
    const before = longest(target.length - 1 - after, size => start - size >= from && !isMark(target, size)
      && haystack.startsWith(target.slice(0, size), start - size) && isEdge(text, start - size, start - size - 1));
    start -= before;
    end += after;
    const found = text.slice(start, end);
    // A word at the start of a sentence keeps its capital.
    const capital = found[0] !== found[0].toLowerCase() && wrong[0] === wrong[0].toLowerCase();
    const replacement = capital ? right.charAt(0).toUpperCase() + right.slice(1) : right;
    if (found === replacement) continue;
    result += text.slice(from, start) + replacement;
    from = end;
    count += 1;
  }
  return { text: result + text.slice(from), count };
}

export function applyCorrections(text: string, corrections: readonly Correction[]): string {
  return corrections.reduce((current, { wrong, right }) => replaceWord(current, wrong, right).text, text);
}

/** How often a word would change, and in how many recordings; a recording can have several texts. */
export function countWord(texts: Iterable<readonly [recording: string, text: string]>, { wrong, right }: Correction): { recordings: number; times: number } {
  const recordings = new Set<string>();
  let times = 0;
  for (const [recording, text] of texts) {
    const { count } = replaceWord(text, wrong, right);
    if (count) recordings.add(recording);
    times += count;
  }
  return { recordings: recordings.size, times };
}

const words = (text: string) => text.split(/\s+/).filter(Boolean);
const bare = (word: string) => {
  let start = 0;
  let end = word.length;
  while (start < end && !wordCharacter(word[start])) start += 1;
  while (end > start && !wordCharacter(word[end - 1])) end -= 1;
  return word.slice(start, end);
};

/** The one word or short name an edit replaced, so the app can offer to fix it everywhere. */
export function changedWord(before: string, after: string): Correction | null {
  const old = words(before);
  const now = words(after);
  let start = 0;
  while (start < old.length && start < now.length && old[start] === now[start]) start += 1;
  let end = 0;
  while (end < old.length - start && end < now.length - start && old[old.length - 1 - end] === now[now.length - 1 - end]) end += 1;
  const removed = old.slice(start, old.length - end);
  const added = now.slice(start, now.length - end);
  if (!removed.length || !added.length || removed.length > 3 || added.length > 3) return null;
  const wrong = bare(removed.join(' '));
  const right = bare(added.join(' '));
  // Short words such as “a” or “is” are right in most other places; a change of capitals alone isn't a wrong word.
  if (wrong.length < 3 || !right || lower(wrong) === lower(right) || !validCorrection(wrong, right)) return null;
  return { wrong, right };
}
