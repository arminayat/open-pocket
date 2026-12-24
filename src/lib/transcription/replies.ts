import { groupWords, storeLines, type SpokenWord, type TranscriptText } from './lines';
import type { ProviderId } from './types';

const MAX_WORDS = 500_000;

function object(value: unknown): Record<string, unknown> {
  return value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : {};
}
const list = (value: unknown): Record<string, unknown>[] => Array.isArray(value) ? value.slice(0, MAX_WORDS).map(object) : [];

/** Reads one kind of word entry; `scale` turns the provider's time unit into seconds. */
function words(items: Record<string, unknown>[], text: string[], speaker: string, scale = 1): (SpokenWord & { who?: string })[] {
  const time = (value: unknown) => typeof value === 'number' && Number.isFinite(value) && value >= 0 ? value * scale : null;
  return items.flatMap(item => {
    const said = text.map(name => item[name]).find(value => typeof value === 'string') as string | undefined;
    const who = item[speaker];
    return said === undefined ? [] : [{ text: said, start: time(item.start), end: time(item.end),
      ...(typeof who === 'string' || typeof who === 'number' ? { who: String(who) } : {}) }];
  });
}

function spoken(provider: ProviderId, body: Record<string, unknown>): (SpokenWord & { who?: string })[] {
  switch (provider) {
    case 'deepgram': {
      const alternative = list(object(list(object(body.results).channels)[0]).alternatives)[0];
      return words(list(object(alternative).words), ['punctuated_word', 'word'], 'speaker');
    }
    case 'assemblyai': return words(list(body.words), ['text'], 'speaker', 0.001);
    case 'elevenlabs': return words(list(body.words).filter(item => item.type !== 'audio_event'), ['text'], 'speaker_id');
    case 'groq': return words(list(body.segments), ['text'], 'speaker');
    default: return [];
  }
}

/** The reply's text as lines with times, and speakers when there is more than one; plain text when it has neither. */
export function transcriptFromReply(provider: ProviderId, body: Record<string, unknown>, text: string): TranscriptText {
  const said = spoken(provider, body);
  const speakers = [...new Set(said.flatMap(word => word.who === undefined ? [] : [word.who]))];
  const several = speakers.length > 1;
  const lines = groupWords(said.map(({ who, ...word }) => ({ ...word, speaker: several && who !== undefined ? speakers.indexOf(who) : null })));
  // Never lose words: a reply whose word list is missing or cut short keeps its plain text instead.
  const letters = (value: string) => value.replace(/\s+/g, '').length;
  if (letters(lines.map(line => line.text).join('')) < letters(text) * 0.9) return { text };
  return storeLines(lines, speakers.map(() => ''));
}
