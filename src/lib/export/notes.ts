import type { SummaryEntry } from '../ai/state';
import type { NoteEntry } from '../notes/state';
import { latestCopy, recordedAt } from '../pocket/recording-list';
import type { LocalRecording } from '../pocket/types';
import { linesOf } from '../transcription/lines';
import { recordingKey, type TranscriptEntry } from '../transcription/state';

/** What `RecordingNote.swift` turns into a Markdown file. */
export interface NoteContent {
  id: string;
  /** Seconds since 1970. */
  recordedAt: number;
  seconds: number;
  title?: string;
  summary?: string;
  notes?: string;
  lines: { text: string; start?: number; speaker?: number }[];
  speakers: string[];
  updated: string;
}

/** A recording with something to read. `version` changes with every part of it, also with one that carries an older date. */
export interface NoteCandidate { recording: LocalRecording; version: string; content(): NoteContent }

export interface NoteSources {
  library: LocalRecording[];
  transcripts: Record<string, TranscriptEntry>;
  summaries: Record<string, SummaryEntry>;
  notes: Record<string, NoteEntry>;
}

/** Opens a recording in Open Pocket. Notes and reminders carry it. */
export const recordingLink = (id: string) => `openpocket://recordings/${encodeURIComponent(id)}`;

/**
 * Recordings that can be exported, newest first. `skip` leaves some out; `waits` holds back ones whose summary is
 * about to be written, so their note gets its title at once.
 */
export function noteCandidates({ library, transcripts, summaries, notes }: NoteSources,
  { skip, waits }: { skip(recording: LocalRecording, transcript?: string): boolean; waits(entry: TranscriptEntry): boolean }): NoteCandidate[] {
  const ids = [...new Set(library.map(recording => recording.id))].sort((a, b) => b.localeCompare(a));
  return ids.flatMap(id => {
    const recording = latestCopy(library, id)!;
    const time = recordedAt(recording);
    if (!time) return [];
    const key = recordingKey(recording);
    const found = transcripts[key];
    const transcript = found?.status === 'complete' && !found.unsaved && found.text?.trim() ? { ...found, text: found.text } : undefined;
    const summary = summaries[key];
    const note = notes[key]?.text.trim() ? notes[key] : undefined;
    if (!transcript && !summary && !note) return [];
    if (!summary && !note && skip(recording, transcript?.text)) return [];
    if (!summary && transcript && waits(transcript)) return [];
    const dates = [transcript, summary, note].map(part => part?.updatedAt ?? '');
    const updated = [...dates].sort().at(-1)!;
    return [{ recording, version: dates.join(' '), content: () => ({
      id, recordedAt: time.getTime() / 1000, seconds: recording.durationSeconds, updated,
      ...(summary ? { title: summary.title, summary: summary.summary } : {}),
      ...(note ? { notes: note.text } : {}),
      lines: transcript ? linesOf(transcript).map(line => ({ text: line.text,
        ...(line.start === null ? {} : { start: line.start }), ...(line.speaker === null ? {} : { speaker: line.speaker }) })) : [],
      speakers: transcript?.speakers ?? [],
    }) }];
  });
}
