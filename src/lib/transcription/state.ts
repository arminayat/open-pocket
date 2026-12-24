import { recordedAt } from '../pocket/recording-list';
import type { LocalRecording } from '../pocket/types';
import { MAX_TRANSCRIPT, validMarks, validSpeakers, type TranscriptText } from './lines';
import { validModelId } from './models';
import { isProviderId, isTranscriptSource } from './providers';
import type { ProviderId, TranscriptSource } from './types';

export interface TranscriptEntry extends Partial<TranscriptText> {
  recordingKey: string;
  provider: TranscriptSource;
  status: 'pending' | 'complete' | 'error';
  jobId?: string;
  model?: string;
  error?: string;
  errorCode?: string;
  updatedAt: string;
  /** Memory-only: a result/job remains usable when local publication fails. */
  unsaved?: boolean;
}

export interface TranscriptionCredentials {
  selectedProvider: ProviderId;
  keys: Partial<Record<ProviderId, string>>;
  /** Chosen model per provider; absent means the provider default. */
  models?: Partial<Record<ProviderId, string>>;
  /** Provider the user agreed to automatic transcription with; absent means off. */
  autoTranscribe?: ProviderId;
  /** They agreed to it for recordings that came through iCloud too. Earlier versions of the question left those out. */
  autoImports?: true;
  /** Whether to ask a provider to tell speakers apart; absent means what the provider includes. */
  speakers?: Partial<Record<ProviderId, boolean>>;
}

export function validApiKey(value: unknown): value is string {
  return typeof value === 'string' && value.length > 0 && value.length <= 4096 && /^[\x21-\x7e]+$/.test(value);
}

/** Relative filename + recorder identity + exact size survive iOS container changes. */
export function recordingKey(recording: LocalRecording): string {
  const filename = recording.uri.split('/').pop();
  if (!filename || !/^[\w-]+\.mp3$/.test(filename) || !recording.id || recording.id.length > 200
    || !Number.isSafeInteger(recording.bytes) || recording.bytes <= 0) {
    throw new Error('The saved recording is invalid.');
  }
  return JSON.stringify([recording.id, filename, recording.bytes]);
}

export function resumableJob(entry: TranscriptEntry | undefined): boolean {
  return Boolean(entry?.jobId && entry.status !== 'complete'
    && entry.errorCode !== 'job-failed' && entry.errorCode !== 'job-not-found');
}

/** Which transcript a recording has: the time of its last change, `pending` while a provider works on one, or none. */
export function transcriptMark(entry: TranscriptEntry | undefined): string | null {
  return entry?.status === 'complete' ? entry.updatedAt : resumableJob(entry) ? 'pending' : null;
}

export function parseTranscriptionCredentials(text: string): TranscriptionCredentials {
  const value = JSON.parse(text);
  if (!value || !isProviderId(value.selectedProvider) || !value.keys || typeof value.keys !== 'object'
    || Array.isArray(value.keys)) throw new Error('Invalid saved transcription settings.');
  const keys: TranscriptionCredentials['keys'] = {};
  for (const [id, key] of Object.entries(value.keys)) {
    if (!isProviderId(id) || !validApiKey(key)) throw new Error('Invalid saved transcription key.');
    keys[id] = key;
  }
  // Older saved settings have no model choices.
  const models: NonNullable<TranscriptionCredentials['models']> = {};
  if (value.models !== undefined) {
    if (!value.models || typeof value.models !== 'object' || Array.isArray(value.models)) throw new Error('Invalid saved transcription models.');
    for (const [id, model] of Object.entries(value.models)) {
      if (!isProviderId(id) || !validModelId(model)) throw new Error('Invalid saved transcription model.');
      models[id] = model;
    }
  }
  if (value.autoTranscribe !== undefined && !isProviderId(value.autoTranscribe)) throw new Error('Invalid saved automatic transcription.');
  const speakers: NonNullable<TranscriptionCredentials['speakers']> = {};
  for (const [id, enabled] of Object.entries(value.speakers ?? {})) {
    if (isProviderId(id) && typeof enabled === 'boolean') speakers[id] = enabled;
  }
  return { selectedProvider: value.selectedProvider, keys, models, ...(value.autoTranscribe ? { autoTranscribe: value.autoTranscribe } : {}),
    ...(value.autoTranscribe && value.autoImports === true ? { autoImports: true } : {}),
    ...(Object.keys(speakers).length ? { speakers } : {}) };
}

/** Times and speakers that fit the text. Ones that don't are dropped: the words matter more. */
export function lineDetails(text: string, marks: unknown, speakers: unknown): Pick<TranscriptText, 'marks' | 'speakers'> {
  const names = validSpeakers(speakers) && speakers.length ? speakers : undefined;
  return validMarks(text, marks, names?.length ?? 0) ? { marks, ...(names ? { speakers: names } : {}) } : {};
}

/** The time of a change, always later than the version it replaces, whatever the clock says. */
export function laterThan(previous: string | undefined, now = Date.now()): string {
  return new Date(Math.max(now, previous ? Date.parse(previous) + 1 : 0)).toISOString();
}

/**
 * The time of a recording's first transcript, or its first automatic summary: when the recording started, however late it
 * is written. Another device may have one that hasn't arrived yet, perhaps corrected by hand, and that one has to win.
 * One the person asked for counts a second more than one made automatically, and one Hex made by itself on a Mac a second less.
 */
export function firstVersionAt(recording: Pick<LocalRecording, 'timestamp'>, isAsked: boolean): string {
  return new Date(Math.min(recordedAt(recording)?.getTime() ?? 0, Date.now()) + (isAsked ? 1000 : 0)).toISOString();
}

export function parseTranscripts(value: unknown): Record<string, TranscriptEntry> {
  if (!Array.isArray(value)) throw new Error('Invalid saved transcripts.');
  const entries: Record<string, TranscriptEntry> = {};
  for (const item of value) {
    if (!item || typeof item !== 'object' || typeof item.recordingKey !== 'string') throw new Error('Invalid transcript.');
    const identity = JSON.parse(item.recordingKey);
    if (!Array.isArray(identity) || identity.length !== 3
      || typeof identity[0] !== 'string' || !identity[0] || identity[0].length > 200
      || typeof identity[1] !== 'string' || !/^[\w-]+\.mp3$/.test(identity[1])
      || !Number.isSafeInteger(identity[2]) || identity[2] <= 0
      || !isTranscriptSource(item.provider) || !['pending', 'complete', 'error'].includes(item.status)
      || typeof item.updatedAt !== 'string' || !Number.isFinite(Date.parse(item.updatedAt))
      || (item.jobId !== undefined && (item.provider !== 'assemblyai' || typeof item.jobId !== 'string' || !/^[A-Za-z0-9_-]{1,160}$/.test(item.jobId)))
      || (item.status === 'complete' && (typeof item.text !== 'string' || item.text.length > MAX_TRANSCRIPT
        || typeof item.model !== 'string' || item.model.length > 100))
      || (item.errorCode !== undefined && (typeof item.errorCode !== 'string' || item.errorCode.length > 80))) {
      throw new Error('Invalid transcript.');
    }
    if (entries[item.recordingKey]) throw new Error('Duplicate saved transcript.');
    // Do not trust persisted provider error text or carry arbitrary fields into the UI.
    entries[item.recordingKey] = {
      recordingKey: item.recordingKey, provider: item.provider, status: item.status, updatedAt: item.updatedAt,
      ...(item.jobId ? { jobId: item.jobId } : {}),
      ...(item.status === 'complete' ? { text: item.text, ...lineDetails(item.text, item.marks, item.speakers), model: item.model } : {}),
      ...(item.errorCode ? { errorCode: item.errorCode } : {}),
    };
  }
  return entries;
}
