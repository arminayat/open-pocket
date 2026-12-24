import { throwaway } from '../pocket/clutter';
import { latestCopy } from '../pocket/recording-list';
import type { LocalRecording } from '../pocket/types';
import { importTranscript } from './import-text';
import type { TranscriptText } from './lines';
import { recordingKey, transcriptMark, type TranscriptEntry } from './state';

/** A text the action "Save Transcript" saved. */
export interface ShortcutText {
  name: string;
  /** The recording's ID. */
  id: string;
  text: string;
  /** `transcriptMark` of the recording when the shortcut got it. */
  transcript: string | null;
  /** In milliseconds. */
  savedAt: number;
}
export interface ShelvedRecording { id: string; file: string; transcript: string | null }

/** The recordings "Get Recording" can choose from. */
export function shelf(library: LocalRecording[], entries: Record<string, TranscriptEntry>, dictations: ReadonlySet<string>): ShelvedRecording[] {
  return library.filter(item => latestCopy(library, item.id) === item && !item.textOnly && !throwaway(item, dictations))
    .map(item => ({ id: item.id, file: item.uri.split('/').at(-1)!, transcript: transcriptMark(entries[recordingKey(item)]) }));
}

/** Gives each text to its recording. `adopt` is false when a text has to wait; `done` removes one that is dealt with. */
export async function collectTexts(texts: ShortcutText[], library: LocalRecording[], forgotten: ReadonlySet<string>, actions: {
  adopt(recording: LocalRecording, transcript: TranscriptText, made: { from: string | null; savedAt: number }): Promise<boolean>;
  done(name: string): Promise<void>;
}): Promise<void> {
  for (const { name, id, text, transcript: from, savedAt } of texts) {
    const recording = latestCopy(library, id);
    // It may belong to a recording that arrived a moment ago and isn't in the library yet.
    if (!recording && !forgotten.has(id)) continue;
    const transcript = importTranscript(text);
    if (!recording || !transcript.text || await actions.adopt(recording, transcript, { from, savedAt })) await actions.done(name);
  }
}
