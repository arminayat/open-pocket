import { parseNotes, type NoteEntry } from '@/lib/notes/state';
import { publishSnapshot, readSnapshot } from './index-snapshots';
import { snapshotFolder } from './snapshot-folder';

export function loadNotes(): Promise<Record<string, NoteEntry>> {
  return readSnapshot(snapshotFolder('notes'), parseNotes, {});
}

export async function saveNotes(entries: Record<string, NoteEntry>): Promise<void> {
  publishSnapshot(snapshotFolder('notes'), Object.values(entries));
}
