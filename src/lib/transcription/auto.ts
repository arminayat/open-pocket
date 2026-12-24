import { latestCopy } from '../pocket/recording-list';
import type { LocalRecording } from '../pocket/types';
import { recordingKey, type TranscriptEntry } from './state';

/** `imports`: whether a recording that came through iCloud counts too, because no other device has or makes its transcript. */
export interface AutoRules { imports(recording: LocalRecording): boolean; skip(recording: LocalRecording): boolean }

/** For the question before anything is sent. `most` also counts recordings whose text may still arrive from iCloud. */
export function waitingNow(what: 'recording' | 'transcript', certain: number, most: number): string {
  return `${most > certain ? 'Up to ' : ''}${most === 1 ? `1 ${what} is` : `${most} ${what}s are`} waiting now.`;
}

/** Recordings automatic transcription would upload, newest first: the copy each page shows, with no transcript or attempt yet. */
export function untranscribed(library: LocalRecording[], entries: Record<string, TranscriptEntry>, rules: AutoRules): LocalRecording[] {
  const ids = [...new Set(library.map(recording => recording.id))].sort((a, b) => b.localeCompare(a));
  return ids.flatMap(id => {
    const recording = latestCopy(library, id);
    if (!recording || recording.textOnly || (recording.transport === 'icloud' && !rules.imports(recording)) || rules.skip(recording)) return [];
    try { return entries[recordingKey(recording)] ? [] : [recording]; }
    catch { return []; }
  });
}
