import { mergeDeletions, type Deletion, type Deletions } from '../pocket/deletions';
import type { DeviceNotes } from './devices';

interface Dependencies {
  loadDeletions(): Promise<Deletions>;
  saveDeletions(value: Deletions): Promise<void>;
  loadDevices(): Promise<DeviceNotes>;
  saveDevices(value: DeviceNotes): Promise<void>;
  now?(): number;
}

const SAVE_ERROR = 'Nothing was deleted: this iPhone could not save the change. Free some storage and try again.';

/** What was deleted and what the person's other devices said last. */
export function createSharedController(deps: Dependencies) {
  let deletions: Deletions = {};
  let devices: DeviceNotes = {};
  let queue: Promise<unknown> = Promise.resolve();
  let loadPromise: Promise<void> | undefined;
  const listeners = new Set<() => void>();
  const notify = () => { for (const listener of listeners) listener(); };

  /** Saved before anyone acts on it: a recording deleted without a record would come back. */
  function record(found: Deletion[]): Promise<void> {
    const work = queue.then(async () => {
      const next = mergeDeletions(deletions, found, (deps.now ?? Date.now)());
      if (next === deletions) return;
      try { await deps.saveDeletions(next); }
      catch { throw new Error(SAVE_ERROR); }
      deletions = next;
      notify();
    });
    queue = work.catch(() => {});
    return work;
  }

  return {
    subscribe(listener: () => void) { listeners.add(listener); return () => { listeners.delete(listener); }; },
    snapshot: () => ({ deletions, devices }),
    load() {
      loadPromise ??= (async () => {
        // An unreadable list isn't worth refusing to start: iCloud holds a copy, and nothing is deleted without one.
        [deletions, devices] = await Promise.all([deps.loadDeletions().catch(() => ({})), deps.loadDevices().catch(() => ({}))]);
        notify();
      })();
      return loadPromise;
    },
    remove(ids: string[], keepText: boolean): Promise<void> {
      const deletedAt = new Date((deps.now ?? Date.now)()).toISOString();
      return record(ids.map(id => ({ id, deletedAt, keepText })));
    },
    /** Takes over what the notes in iCloud say. Returns everything that is deleted. Of `unread` ones the last version counts. */
    async adopt(notes: DeviceNotes, unread: string[]): Promise<Deletions> {
      await record(Object.values(notes).flatMap(note => note.deletions));
      const next = { ...Object.fromEntries(Object.entries(devices).filter(([id]) => unread.includes(id))), ...notes };
      if (JSON.stringify(next) !== JSON.stringify(devices)) {
        devices = next;
        notify();
        await deps.saveDevices(next).catch(() => {});
      }
      return deletions;
    },
  };
}
