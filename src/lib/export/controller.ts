import type { NativeExport, NoteOutcome } from '../../../modules/pocket-export';
import { splitTodos, type Todo } from '../ai/todos';
import type { SummaryEntry } from '../ai/state';
import type { LocalRecording } from '../pocket/types';
import { recordingLink, type NoteCandidate } from './notes';
import { NO_EXPORT, type ExportRecords } from './state';

interface Dependencies {
  load(): Promise<ExportRecords>;
  save(value: ExportRecords): Promise<void>;
  native(): NativeExport;
  /** `From “Weekly planning”, 23 December` for the text of a reminder. */
  describe(recording: LocalRecording, title?: string): string;
  onError(context: string, cause: unknown): void;
}

const SAVE_EVERY = 25;
const message = (cause: unknown, fallback: string) => cause instanceof Error && cause.message ? cause.message : fallback;

/** One owner of what leaves the app by itself: notes in the chosen folder and to-dos in Reminders. */
export function createExportController(deps: Dependencies) {
  let records = NO_EXPORT;
  let loading = true;
  let progress: { done: number; total: number } | null = null;
  let error: string | null = null;
  /** Notes iCloud still has to download before they can be compared. */
  let waiting = 0;
  /** How often a folder was chosen. The same one again counts too: that is how someone tries again after a problem. */
  let chosen = 0;
  let next: NoteCandidate[] | null = null;
  let loadPromise: Promise<void> | undefined;
  const listeners = new Set<() => void>();
  const notify = () => { for (const listener of listeners) listener(); };

  async function change(update: Partial<ExportRecords>): Promise<boolean> {
    const before = records;
    records = { ...records, ...update };
    notify();
    try { await deps.save(records); return true; }
    catch (cause) {
      deps.onError('Saving export settings', cause);
      records = before;
      error = 'The export settings could not be saved. Free some storage and try again.';
      notify();
      return false;
    }
  }

  async function writeAll(candidates: NoteCandidate[]) {
    const { folder } = records;
    const due = candidates.filter(item => records.exported[item.recording.id] !== item.version);
    if (!folder || !due.length) return;
    const native = deps.native();
    progress = { done: 0, total: due.length };
    error = null;
    notify();
    let failed = 0;
    let waits = 0;
    try {
      const opened = await native.open(folder.bookmark);
      // The folder may have been renamed or moved since. It is still the one the person chose.
      if (records.folder === folder) records = { ...records, folder: opened, path: opened.path };
      for (const { recording, version, content } of due) {
        // Another folder, or none, was chosen meanwhile.
        if (records.folder?.path !== opened.path) return;
        const known = records.exported[recording.id] !== undefined;
        const { audio } = records;
        let outcome: NoteOutcome | null = null;
        try { outcome = await native.write(JSON.stringify(content()), known, audio && !recording.textOnly ? recording.uri : null); }
        catch (cause) { failed++; deps.onError(`Exporting ${recording.id}`, cause); }
        if (outcome === 'waiting') waits++;
        // A folder chosen meanwhile doesn't have this note. One without the audio that is wanted since is still due.
        else if (outcome && records.path === opened.path) {
          records = { ...records, exported: { ...records.exported, [recording.id]: records.audio === audio ? version : '' } };
        }
        progress = { done: progress.done + 1, total: due.length };
        notify();
        if (progress.done % SAVE_EVERY === 0) await deps.save(records);
      }
      if (failed) error = `${failed === 1 ? 'One note' : `${failed} notes`} could not be written. Open Pocket tries again the next time you open it.`;
    } catch (cause) {
      deps.onError('Exporting notes', cause);
      error = message(cause, 'The notes could not be exported.');
    } finally {
      waiting = waits;
      await deps.save(records).catch(cause => deps.onError('Saving what was exported', cause));
      await native.close().catch(() => {});
    }
  }

  const api = {
    subscribe(listener: () => void) { listeners.add(listener); return () => { listeners.delete(listener); }; },
    snapshot() {
      const { folder, audio, autoReminders, list, exported } = records;
      return { loading, progress, error, waiting, chosen, folder, audio, autoReminders, list, count: Object.keys(exported).length };
    },
    load() {
      loadPromise ??= deps.load().then(value => { records = value; }, cause => {
        deps.onError('Loading export settings', cause);
        error = 'The export settings could not be read. Choose the folder again.';
      }).then(() => { loading = false; notify(); });
      return loadPromise;
    },
    clearError() { error = null; notify(); },

    /** Asks for a folder. True once one was chosen. */
    async chooseFolder(): Promise<boolean> {
      try {
        const folder = await deps.native().pickFolder();
        if (!folder) return false;
        error = null;
        chosen++;
        return await change({ folder, path: folder.path, exported: folder.path === records.path ? records.exported : {} });
      } catch (cause) {
        deps.onError('Choosing an export folder', cause);
        error = message(cause, 'The folder could not be opened. Choose another one.');
        notify();
        return false;
      }
    },
    /** Notes that were written stay where they are. */
    async stop() { if (await change({ folder: null })) { error = null; notify(); } },
    async setAudio(audio: boolean) {
      // Notes that are already there get their audio too.
      await change({ audio, ...(audio ? { exported: Object.fromEntries(Object.keys(records.exported).map(id => [id, ''])) } : {}) });
    },
    /** Writes every note that is new or changed. A call during a run is done right after it. */
    async run(candidates: NoteCandidate[]) {
      if (loading || !records.folder) return;
      next = candidates;
      if (progress) return;
      while (next) {
        const current: NoteCandidate[] = next;
        next = null;
        try { await writeAll(current); } catch (cause) { deps.onError('Exporting notes', cause); }
        progress = null;
        notify();
      }
    },

    setAutoReminders: (autoReminders: boolean) => change({ autoReminders }),
    setList: (list: ExportRecords['list']) => change({ list }),
    /** The to-dos of a recording that are in Reminders already. Empty without access. */
    async inReminders(id: string): Promise<string[]> {
      const native = deps.native();
      return native.remindersAccess() === 'granted' ? native.reminderTitles(recordingLink(id)) : [];
    },
    async addTodos(recording: LocalRecording, title: string | undefined, todos: Todo[]): Promise<void> {
      await deps.native().addReminders(todos, deps.describe(recording, title), recordingLink(recording.id), records.list?.id ?? null);
    },
    /** For a summary this iPhone just wrote. A rewritten one adds nothing when its recording has reminders already. */
    async addAutomatically(recording: LocalRecording, summary: SummaryEntry): Promise<void> {
      if (!records.autoReminders) return;
      const { todos } = splitTodos(summary.summary);
      if (!todos.length || deps.native().remindersAccess() !== 'granted') return;
      if ((await api.inReminders(recording.id)).length) return;
      await api.addTodos(recording, summary.title, todos);
    },
  };
  return api;
}
