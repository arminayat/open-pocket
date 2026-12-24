import { groupWords, MAX_SPEAKER_NAME, MAX_SPEAKERS, splitText, storeLines, type TranscriptLine, type TranscriptText } from './lines';

const CUE = /^(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})\s*-->\s*(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})/;
/** The same on one line with the words, as Whisper prints it: `[00:00.000 --> 00:05.000]  Hello`. */
const INLINE_CUE = /^\[([\d:.,]+\s*-->\s*[\d:.,]+)\]\s*(.*)$/;
/** `[0:12]`, `(00:12)`, `00:00:12`, `0:12 -` or `(0:12 - 0:15)` at the start of a line. */
const STAMP = /^[[(]?(?:(\d{1,2}):)?(\d{1,2}):([0-5]\d)(?:[.,]\d+)?(?:\s*[-–—]\s*(?:\d{1,2}:)?\d{1,2}:[0-5]\d(?:[.,]\d+)?)?[\])]?\s*[-–—:]?\s*/;
/** A name and a time above the words or before them: `Anna Berg  0:12`, `Anna (0:12): Hello`. */
const HEAD = /^([^\s:.!?,;[(][^:.!?,;[(]{0,39}?):?\s+(?:((?:\d{1,2}:)?\d{1,2}:[0-5]\d)|[[(]((?:\d{1,2}:)?\d{1,2}:[0-5]\d)(?:[.,]\d+)?[\])]:?\s*(.*))$/;
/** A short name before a colon, as in `Anna Berg: Hello`. */
const NAME = /^([^\s:.!?,;][^:.!?,;\n]{0,39}):\s+(?=\S)/;

/** Who speaks in WebVTT: `<v Anna Berg>Hello</v>`. */
const VOICE = /^<v(?:\.[^\s>]*)?\s+([^>]+)>/;

const seconds = (hours: string | undefined, minutes: string, rest: string, fraction = '0') =>
  Number(hours ?? 0) * 3600 + Number(minutes) * 60 + Number(rest) + Number(`0.${fraction}`);

/** Subtitles (SRT, WebVTT): every cue has its own times. */
function subtitles(rows: string[]): TranscriptLine[] {
  const cues: TranscriptLine[] = [];
  let cue: TranscriptLine | null = null;
  for (const row of rows) {
    const times = CUE.exec(row);
    if (times) {
      cue = { text: '', start: seconds(times[1], times[2], times[3], times[4]), end: seconds(times[5], times[6], times[7], times[8]), speaker: null };
      cues.push(cue);
    } else if (!row) cue = null;
    else if (cue) cue.text = `${cue.text} ${row.replace(VOICE, (_, name: string) => `${name.replace(/[:.!?,;]/g, '').trim()}: `).replace(/<[^>]*>/g, '')}`.trim();
  }
  return cues.filter(item => item.text);
}

/** Puts what other apps write into the forms read below. */
function rowsOf(raw: string): string[] {
  const rows = raw.replace(/^\ufeff/, '').replace(/\r\n?/g, '\n').replace(/\*\*/g, '').split('\n').map(row => row.trim())
    .flatMap(row => { const cue = INLINE_CUE.exec(row); return cue ? [cue[1], cue[2]] : [row]; });
  const filled = rows.filter(Boolean);
  // A heading has words after it; a list of names and times has not.
  const heads = filled.filter((row, index) => {
    const head = HEAD.exec(row);
    return head && (head[4] || (index + 1 < filled.length && !HEAD.test(filled[index + 1])));
  }).length;
  if (heads < 2 || heads < filled.length / 4) return rows;
  return rows.map(row => { const head = HEAD.exec(row); return head ? `${head[2] ?? head[3]} ${head[1]}: ${head[4] ?? ''}`.trim() : row; });
}

/**
 * A transcript written by another app. Times and names are kept where the text has them, so its lines can be tapped to
 * hear them like any other transcript's.
 */
export function importTranscript(raw: string): TranscriptText {
  const rows = rowsOf(raw);
  const cues = rows.some(row => CUE.test(row));
  let lines: TranscriptLine[];
  if (cues) lines = subtitles(rows);
  else {
    const filled = rows.filter(Boolean);
    const stamped = filled.filter(row => STAMP.test(row)).length;
    if (!stamped || stamped < filled.length / 4) lines = splitText(rows.join('\n'));
    else {
      lines = [];
      for (const row of filled) {
        const time = STAMP.exec(row);
        const text = row.slice(time?.[0].length ?? 0).trim();
        const last = lines[lines.length - 1];
        // Some apps put the time, or the time and the name, on a line of its own above the words.
        if (!time && last) last.text = `${last.text} ${text}`.trim();
        else lines.push({ text, start: time ? seconds(time[1], time[2], time[3]) : null, end: null, speaker: null });
      }
    }
  }
  let names: string[] = [];
  const named = lines.filter(line => NAME.test(line.text)).length;
  // One line with a colon is a sentence; names come with most lines, or at least with several.
  if (named >= 2 && named >= lines.length / 4) {
    let speaker: number | null = null;
    const spoken = lines.map(line => {
      const name = NAME.exec(line.text);
      if (name) {
        const found = name[1].trim().slice(0, MAX_SPEAKER_NAME);
        speaker = names.indexOf(found);
        if (speaker < 0) speaker = names.push(found) - 1;
      }
      return { ...line, text: line.text.slice(name?.[0].length ?? 0), speaker };
    });
    // So many are headings, such as numbered questions or dates.
    if (names.length <= MAX_SPEAKERS) lines = spoken; else names = [];
  }
  // Subtitles break sentences to fit a screen; put them back together.
  if (cues) lines = groupWords(lines.map(line => ({ ...line, text: `${line.text} ` })));
  // “Speaker 1” is what an unnamed speaker is called here anyway.
  return storeLines(lines, names.map((name, index) => name === `Speaker ${index + 1}` ? '' : name));
}
