import type { Recording } from './types';

const SHORT_SECONDS = 4;
const DICTATION_SECONDS = 5 * 60;
const SILENT_SECONDS = 10 * 60;

/** An accidental press, or what Pocket recorded while it was the Mac's dictation microphone. */
export function throwaway(recording: Recording, dictations: ReadonlySet<string>): boolean {
  return recording.durationSeconds < SHORT_SECONDS
    || (dictations.has(recording.id) && recording.durationSeconds < DICTATION_SECONDS);
}

/**
 * Recordings kept out of the way: throwaway ones, and ones whose finished transcript has no words. Anything the person
 * wrote about or has a summary for is never one of them, and neither is a long recording.
 */
export function isClutter(recording: Recording, dictations: ReadonlySet<string>, kept: { transcript?: string; written: boolean }): boolean {
  if (kept.written) return false;
  if (kept.transcript?.trim()) return false;
  return throwaway(recording, dictations) || (kept.transcript !== undefined && recording.durationSeconds < SILENT_SECONDS);
}
