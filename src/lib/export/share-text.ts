import { dueDay, plainSummary, splitTodos } from '../ai/todos';
import type { SummaryEntry } from '../ai/state';
import { readableText, type TranscriptText } from '../transcription/lines';

/** A recording as text for a message or a mail: what matters first, the transcript last. */
export function shareText({ title, when, summary, notes, transcript }: {
  title?: string; when: string; summary?: SummaryEntry; notes?: string; transcript?: TranscriptText;
}): string {
  const { body, todos } = splitTodos(summary?.summary ?? '');
  return [
    title ? `${title}\n${when}` : when,
    plainSummary(body),
    todos.length ? `To-dos\n${todos.map(todo => `- ${todo.text}${todo.due ? ` (${dueDay(todo.due)})` : ''}`).join('\n')}` : '',
    notes?.trim() ? `Notes\n${notes.trim()}` : '',
    transcript?.text.trim() ? `Transcript\n${readableText(transcript)}` : '',
  ].filter(Boolean).join('\n\n');
}
