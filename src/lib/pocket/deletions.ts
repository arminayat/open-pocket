import type { LocalRecording, Recording } from './types';

/**
 * A recording the person deleted. The record outlives the recording, so every device, the recorder included, can
 * delete its copy later and none of them brings it back.
 */
export interface Deletion {
  id: string;
  deletedAt: string;
  /** Only the audio is deleted; transcript, summary and notes stay. */
  keepText: boolean;
}
export type Deletions = Readonly<Record<string, Deletion>>;

const ID = /^\d{4}-\d{2}-\d{2}\/[A-Za-z0-9._-]{1,80}$/;
/** By then every device in use has seen it. */
const KEPT_FOR_MS = 365 * 24 * 60 * 60 * 1000;

export function parseDeletions(value: unknown): Deletion[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap(item => {
    const { id, deletedAt, keepText } = item && typeof item === 'object' ? item as Partial<Deletion> : {};
    return typeof id === 'string' && ID.test(id) && typeof deletedAt === 'string' && Number.isFinite(Date.parse(deletedAt))
      ? [{ id, deletedAt, keepText: keepText === true }] : [];
  });
}

/** Everything any device deleted. Deleting it all wins over keeping the text, whichever came first. */
export function mergeDeletions(known: Deletions, found: Iterable<Deletion>, now = Date.now()): Deletions {
  let merged = known;
  for (const next of found) {
    const current = merged[next.id];
    if (current && (!current.keepText || next.keepText)) continue;
    if (!current && now - Date.parse(next.deletedAt) > KEPT_FOR_MS) continue;
    merged = { ...merged, [next.id]: next };
  }
  return merged;
}

/** The recorder's list without what was deleted; a recording whose text was kept is listed from the library. */
export function withoutDeleted<T extends Recording>(recordings: T[], deletions: Deletions): T[] {
  return recordings.filter(recording => !deletions[recording.id]);
}

/** What a device still has to delete from its own library: whole recordings, or audio whose text stays. */
export function pendingRemovals(library: LocalRecording[], deletions: Deletions): LocalRecording[] {
  return library.filter(recording => deletions[recording.id] && !(deletions[recording.id].keepText && recording.textOnly));
}
