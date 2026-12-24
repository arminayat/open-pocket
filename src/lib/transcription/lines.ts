/** One line of a transcript: what was said, when and by whom. */
export interface TranscriptLine {
  text: string;
  /** Seconds from the start of the recording; null when the app that transcribed it gave no times. */
  start: number | null;
  end: number | null;
  /** Position in the transcript's `speakers`; null when nobody told the speakers apart. */
  speaker: number | null;
}

/** A transcript as it is stored: plain text with a line break between lines, and what is known about each line. */
export interface TranscriptText {
  text: string;
  /** Start, end (milliseconds) and speaker of each line, -1 where unknown. Absent when nothing is known. */
  marks?: number[];
  /** Names by speaker number; an empty name is shown as `Speaker 1`. */
  speakers?: string[];
}

export interface SpokenWord { text: string; start?: number | null; end?: number | null; speaker?: number | null }

/** Characters in a stored transcript: a day of talking has about half as many. */
export const MAX_TRANSCRIPT = 2_000_000;
export const MAX_SPEAKERS = 40;
export const MAX_SPEAKER_NAME = 60;
const COMFORTABLE = 120;
const LONGEST = 300;

/** Scripts written without spaces between words: Chinese, Japanese and Thai, with their punctuation. */
export const UNSPACED = /[\u0e00-\u0e7f\u3000-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uff00-\uffef]/;
const SENTENCE_END = /[.!?…。！？]["'”’»)\]]*$/;

function append(line: string, next: string): string {
  if (!line) return next.trimStart();
  if (/\s$/.test(line) || /^\s/.test(next)) return `${line.trimEnd()} ${next.trimStart()}`;
  return UNSPACED.test(line[line.length - 1]) || UNSPACED.test(next[0]) ? line + next : `${line} ${next}`;
}

/** Joins spoken words into lines a person can read and tap: a new one per speaker, after a pause, or at a sentence end. */
export function groupWords(words: Iterable<SpokenWord>): TranscriptLine[] {
  const lines: TranscriptLine[] = [];
  let line: TranscriptLine | null = null;
  for (const word of words) {
    const text = word.text.replace(/\s+/g, ' ');
    if (!text.trim()) { if (line && text) line.text = `${line.text.trimEnd()} `; continue; }
    const speaker = word.speaker ?? null;
    if (line) {
      const said: string = line.text.trimEnd();
      const pause = line.end !== null && word.start != null ? word.start - line.end : 0;
      const sentence = SENTENCE_END.test(said);
      if (speaker !== line.speaker || pause >= 2 || (sentence && (said.length >= COMFORTABLE || (pause >= 0.7 && said.length >= 40)))
        || said.length + text.length > LONGEST) line = null;
    }
    if (!line) {
      line = { text: '', start: word.start ?? null, end: word.end ?? word.start ?? null, speaker };
      lines.push(line);
    }
    line.text = append(line.text, text);
    if (word.end != null) line.end = Math.max(line.end ?? 0, word.end);
  }
  return lines.map(item => ({ ...item, text: item.text.trim() })).filter(item => item.text);
}

/**
 * Splits text without times into readable lines, keeping the line breaks it has. `forTimes` cuts finer, for lines that
 * are about to get their times: tapping one should start near the words.
 */
export function splitText(text: string, forTimes = false): TranscriptLine[] {
  return text.split(/\r\n?|\n/).flatMap(paragraph => paragraph.trim().length <= (forTimes ? COMFORTABLE : LONGEST)
    ? paragraph.trim() ? [{ text: paragraph.replace(/\s+/g, ' ').trim(), start: null, end: null, speaker: null }] : []
    : groupWords(paragraph.replace(/([。！？])/g, '$1 ').split(/\s+/).map(word => ({ text: word }))));
}

const mark = (seconds: number | null) => seconds === null ? -1 : Math.max(0, Math.round(seconds * 1000));

/** Marks must describe exactly the text's lines; anything else is dropped rather than shown at the wrong place. */
export function validMarks(text: string, marks: unknown, speakers: number): marks is number[] {
  return Array.isArray(marks) && marks.length === text.split('\n').length * 3
    && marks.every((value, index) => Number.isSafeInteger(value) && value >= -1 && (index % 3 !== 2 || value < speakers));
}

export function validSpeakers(value: unknown): value is string[] {
  return Array.isArray(value) && value.length <= MAX_SPEAKERS
    && value.every(name => typeof name === 'string' && name.length <= MAX_SPEAKER_NAME && !/[\x00-\x1f\x7f]/.test(name));
}

/**
 * The stored form of a transcript. Speakers nobody speaks as any more are dropped, and equal names become one speaker.
 * With more speakers than a transcript can hold, the rest are unknown.
 */
export function storeLines(lines: TranscriptLine[], speakers: readonly string[] = []): TranscriptText {
  const kept = lines.map(line => ({ ...line, text: line.text.replace(/\s+/g, ' ').trim() })).filter(line => line.text);
  const names: string[] = [];
  const position = new Map<number, number | null>();
  const numbered = kept.map(line => {
    if (line.speaker === null) return line;
    let next = position.get(line.speaker);
    if (next === undefined) {
      const name = (speakers[line.speaker] ?? '').trim().slice(0, MAX_SPEAKER_NAME);
      next = name ? names.indexOf(name) : -1;
      if (next < 0) next = names.length < MAX_SPEAKERS ? names.push(name) - 1 : null;
      position.set(line.speaker, next);
    }
    return { ...line, speaker: next };
  });
  const text = numbered.map(line => line.text).join('\n');
  if (numbered.every(line => line.start === null && line.speaker === null)) return { text };
  return { text, marks: numbered.flatMap(line => [mark(line.start), mark(line.end), line.speaker ?? -1]),
    ...(names.length ? { speakers: names } : {}) };
}

/** The lines of a stored transcript; text saved without marks is split into readable lines. */
export function linesOf(transcript: TranscriptText): TranscriptLine[] {
  const { text, marks } = transcript;
  if (!marks) return splitText(text);
  return text.split('\n').map((line, index) => {
    const [start, end, speaker] = marks.slice(index * 3, index * 3 + 3);
    return { text: line, start: start < 0 ? null : start / 1000, end: end < 0 ? null : end / 1000, speaker: speaker < 0 ? null : speaker };
  });
}

export function speakerName(speakers: readonly string[] | undefined, speaker: number): string {
  return speakers?.[speaker] || `Speaker ${speaker + 1}`;
}

/** The lines where speakers without a name speak for the first time. */
export function firstUnnamed(lines: readonly TranscriptLine[], speakers: readonly string[] | undefined): Set<number> {
  const first = new Map<number, number>();
  lines.forEach(({ speaker }, index) => { if (speaker !== null && !first.has(speaker)) first.set(speaker, index); });
  return new Set([...first].filter(([speaker]) => !speakers?.[speaker]).map(([, index]) => index));
}

/** `3:07`, or `1:03:07` from an hour on. */
export function clock(seconds: number): string {
  const whole = Math.max(0, Math.floor(seconds));
  const hours = Math.floor(whole / 3600);
  const minutes = Math.floor(whole / 60) % 60;
  const two = (value: number) => String(value).padStart(2, '0');
  return hours ? `${hours}:${two(minutes)}:${two(whole % 60)}` : `${minutes}:${two(whole % 60)}`;
}

/** Text for reading elsewhere: each speaker's turn starts with their name, and with its time when `times` is on. */
export function readableText(transcript: TranscriptText, times = false): string {
  const lines = linesOf(transcript);
  if (!lines.some(line => line.speaker !== null)) {
    return lines.map(line => times && line.start !== null ? `[${clock(line.start)}] ${line.text}` : line.text).join('\n');
  }
  const turns: { head: string; speaker: number | null; text: string[] }[] = [];
  for (const line of lines) {
    const last = turns[turns.length - 1];
    if (last && last.speaker === line.speaker) { last.text.push(line.text); continue; }
    const name = line.speaker === null ? '' : speakerName(transcript.speakers, line.speaker);
    turns.push({ head: `${times && line.start !== null ? `[${clock(line.start)}] ` : ''}${name}`.trim(), speaker: line.speaker, text: [line.text] });
  }
  return turns.map(turn => `${turn.head ? `${turn.head}: ` : ''}${turn.text.join(' ')}`).join('\n');
}

/** One line corrected: its words, or who said it (`speaker` may be a new name). An emptied line disappears. */
export function editLine(transcript: TranscriptText, index: number, text: string, speaker?: string | number | null): TranscriptText {
  const lines = linesOf(transcript);
  const speakers = [...transcript.speakers ?? []];
  const line = lines[index];
  if (!line) return transcript;
  let next = speaker === undefined ? line.speaker : speaker;
  if (typeof next === 'string') {
    const name = next.trim();
    // A speaker without a name yet is shown as “Speaker 1” and keeps that position.
    next = name ? lines.reduce((highest, item) => Math.max(highest, item.speaker ?? -1), speakers.length - 1) + 1 : null;
    if (next !== null) { while (speakers.length < next) speakers.push(''); speakers.push(name); }
  }
  lines[index] = { ...line, text, speaker: next };
  return storeLines(lines, speakers);
}

/** Whether a line still says the same, by the same people, as when it was opened: a transcript can be replaced meanwhile. */
export function isUnchanged(opened: TranscriptText, now: TranscriptText, index: number): boolean {
  const seen = (item: TranscriptText) => JSON.stringify([linesOf(item)[index], item.speakers ?? []]);
  return opened === now || seen(opened) === seen(now);
}

/** Names a speaker in the whole transcript. The name of another speaker makes them one person. */
export function renameSpeaker(transcript: TranscriptText, speaker: number, name: string): TranscriptText {
  const speakers = [...transcript.speakers ?? []];
  while (speakers.length <= speaker) speakers.push('');
  speakers[speaker] = name;
  return storeLines(linesOf(transcript), speakers);
}

/** The line being spoken at a moment: the last one that has started. */
export function lineAt(lines: readonly TranscriptLine[], seconds: number): number {
  let found = -1;
  for (let index = 0; index < lines.length; index++) {
    const { start } = lines[index];
    if (start === null) continue;
    if (start > seconds + 0.05) break;
    found = index;
  }
  return found;
}

/** Names given in any transcript, the most used first, to choose from instead of typing them again. */
export function knownSpeakers(transcripts: Iterable<Partial<TranscriptText>>): string[] {
  const uses = new Map<string, number>();
  for (const { speakers = [] } of transcripts) for (const name of speakers) if (name) uses.set(name, (uses.get(name) ?? 0) + 1);
  return [...uses].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).map(([name]) => name);
}
