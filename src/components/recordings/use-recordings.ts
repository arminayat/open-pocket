import { useMemo } from 'react';
import { useAi } from '@/contexts/ai-context';
import { useNotes } from '@/contexts/notes-context';
import { usePocket } from '@/contexts/pocket-context';
import { useTranscription } from '@/contexts/transcription-context';
import type { SummaryEntry } from '@/lib/ai/state';
import { plainSummary, splitTodos } from '@/lib/ai/todos';
import { isClutter } from '@/lib/pocket/clutter';
import { latestCopy, mergeRecordings, recordingDay } from '@/lib/pocket/recording-list';
import type { LocalRecording, Recording } from '@/lib/pocket/types';
import type { Searchable } from '@/lib/search';
import { linesOf } from '@/lib/transcription/lines';
import { recordingKey, type TranscriptEntry } from '@/lib/transcription/state';

/** A recording with what the lists show of it. */
export interface RecordingItem {
  recording: Recording;
  /** The copy on this iPhone, if there is one. */
  local?: LocalRecording;
  title?: string;
  transcript?: string;
  text: Searchable;
}
export interface RecordingDay { day: string; items: RecordingItem[] }

function keyOf(local: LocalRecording | undefined): string | null {
  try { return local ? recordingKey(local) : null; } catch { return null; }
}

/** Remembers a text per entry: entries are replaced when they change, never edited. */
function remembered<Entry extends object>(make: (entry: Entry) => string): (entry: Entry) => string {
  const known = new WeakMap<Entry, string>();
  return entry => {
    const text = known.get(entry) ?? make(entry);
    known.set(entry, text);
    return text;
  };
}
/** The text in the lines the transcript page shows, so a found line can be opened. */
const spoken = remembered((entry: TranscriptEntry) => entry.marks || !entry.text ? entry.text ?? ''
  : linesOf({ text: entry.text }).map(line => line.text).join('\n'));
/** The summary the way it reads on the page. */
const written = remembered(({ summary }: SummaryEntry) => {
  const { body, todos } = splitTodos(summary);
  return plainSummary([body, ...todos.map(todo => todo.text)].join('\n'));
});

export function byDay(items: RecordingItem[]): RecordingDay[] {
  const days: RecordingDay[] = [];
  for (const item of items) {
    const day = recordingDay(item.recording);
    if (days.at(-1)?.day === day) days.at(-1)!.items.push(item);
    else days.push({ day, items: [item] });
  }
  return days;
}

/** All recordings, newest first: the ones to show, and the short or empty ones kept out of the way. */
export function useRecordings(): { shown: RecordingItem[]; clutter: RecordingItem[] } {
  const { recordings, library, dictations } = usePocket();
  const { entries: summaries } = useAi();
  const { entries: notes } = useNotes();
  const { entries: transcripts } = useTranscription();
  return useMemo(() => {
    const shown: RecordingItem[] = [];
    const clutter: RecordingItem[] = [];
    for (const recording of mergeRecordings(recordings, library)) {
      const local = latestCopy(library, recording.id);
      const key = keyOf(local);
      const summary = key ? summaries[key] : undefined;
      const note = key ? notes[key]?.text.trim() : undefined;
      const entry = key ? transcripts[key] : undefined;
      const transcript = entry?.status === 'complete' ? spoken(entry) : undefined;
      const item: RecordingItem = { recording, local, title: summary?.title, transcript, text: { id: recording.id, title: summary?.title,
        summary: summary && written(summary), notes: note, transcript, speakers: entry?.speakers?.filter(Boolean).join(', ') } };
      (isClutter(recording, dictations, { transcript, written: Boolean(summary || note) }) ? clutter : shown).push(item);
    }
    return { shown, clutter };
  }, [recordings, library, dictations, summaries, notes, transcripts]);
}
