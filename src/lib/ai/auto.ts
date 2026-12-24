import { latestCopy } from '../pocket/recording-list';
import type { LocalRecording } from '../pocket/types';
import { readableText } from '../transcription/lines';
import { recordingKey, type TranscriptEntry } from '../transcription/state';
import type { SummaryEntry } from './state';

export interface SummaryCandidate { recording: LocalRecording; transcript: string }

/**
 * Recordings automatic summaries would send, newest first: the copy each page shows, with a transcript and no summary.
 * `imports`: whether one that came through iCloud counts too, because no other device has or writes its summary.
 */
export function unsummarized(library: LocalRecording[], transcripts: Record<string, TranscriptEntry>,
  summaries: Record<string, SummaryEntry>, imports: (recording: LocalRecording) => boolean): SummaryCandidate[] {
  const ids = [...new Set(library.map(recording => recording.id))].sort((a, b) => b.localeCompare(a));
  return ids.flatMap(id => {
    const recording = latestCopy(library, id);
    if (!recording || (recording.transport === 'icloud' && !imports(recording))) return [];
    try {
      const key = recordingKey(recording);
      const transcript = transcripts[key];
      const text = transcript?.status === 'complete' && !transcript.unsaved ? transcript.text?.trim() : '';
      // With the speakers' names, so the summary says who said what.
      return text && !summaries[key] ? [{ recording, transcript: readableText({ ...transcript, text }) }] : [];
    } catch { return []; }
  });
}

/** The summary of the copy a recording's page shows, if any. */
export function summaryFor(library: LocalRecording[], summaries: Record<string, SummaryEntry>, id: string): SummaryEntry | undefined {
  const recording = latestCopy(library, id);
  if (!recording) return undefined;
  try { return summaries[recordingKey(recording)]; } catch { return undefined; }
}
