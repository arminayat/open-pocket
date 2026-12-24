import type { LocalRecording, Recording } from './types';

/** First recording (listing is newest first) with no local copy that wasn't skipped this connection. */
export function nextAutoDownload(recordings: Recording[], library: LocalRecording[], skipped: ReadonlySet<string>): Recording | null {
  return recordings.find(item => !skipped.has(item.id) && !library.some(file => file.id === item.id)) ?? null;
}

/**
 * Whether the list of recordings still shows what is on the recorder. One that ended since it was read is missing in it, or
 * listed only as long as it was then, so nothing may be fetched by it.
 */
export function createListAge() {
  let changes = 0;
  let tried = -1;
  let read = -1;
  return {
    /** A recording ended, or reading was cut short. */
    changed() { changes += 1; },
    /** Reading begins. Hand what it returns to `finished` once the list is complete. */
    begin() { tried = changes; return changes; },
    finished(since: number) { read = since; },
    isCurrent: () => read === changes,
    /** Something changed since the last attempt. One that failed isn't repeated at once. */
    isDue: () => tried !== changes,
  };
}

/** Spacing between automatic reconnects, so an absent or asleep recorder doesn't keep Bluetooth busy. */
export const AUTO_RECONNECT_RETRY_MS = 30_000;

export function autoReconnectDue(lastAttempt: number | null, now: number): boolean {
  return lastAttempt === null || now - lastAttempt >= AUTO_RECONNECT_RETRY_MS;
}
