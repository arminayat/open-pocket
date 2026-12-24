import assert from 'node:assert/strict';
import test from 'node:test';
import type { ExportFolder, NativeExport, NoteOutcome, RemindersAccess } from '../modules/pocket-export';
import { createExportController } from '../src/lib/export/controller';
import { noteCandidates, recordingLink, type NoteContent, type NoteSources } from '../src/lib/export/notes';
import { NO_EXPORT, parseExport, type ExportRecords } from '../src/lib/export/state';
import type { LocalRecording } from '../src/lib/pocket/types';
import { recordingKey } from '../src/lib/transcription/state';

const recording = (time: string, seconds = 60): LocalRecording => ({ id: `2026-12-23/20261223${time}`, date: '2026-12-23', timestamp: `20261223${time}`,
  durationSeconds: seconds, uri: `file:///Documents/recordings/${time}.mp3`, bytes: 1000, transport: 'bluetooth', downloadedAt: '2026-12-23T14:00:00.000Z' });
const [one, two, three] = [recording('100000'), recording('110000'), recording('120000')];
const at = (minute: number) => `2026-12-23T15:${String(minute).padStart(2, '0')}:00.000Z`;

function sources(): NoteSources {
  return {
    library: [one, two, three],
    transcripts: Object.fromEntries([one, two].map((item, index) => [recordingKey(item), { recordingKey: recordingKey(item), provider: 'groq' as const,
      status: 'complete' as const, text: 'Hello.\nFine.', marks: [0, 1000, 0, 1500, 2000, 1], speakers: ['Katrin', ''], model: 'm', updatedAt: at(index) }])),
    summaries: { [recordingKey(one)]: { recordingKey: recordingKey(one), provider: 'chatgpt', model: 'm', title: 'Plans', summary: 'Gist.\n\nTo-dos:\n- Call Jon', updatedAt: at(5) } },
    notes: {},
  };
}
const all = { skip: () => false, waits: () => false };

test('a note is made of everything known about a recording, and dated by its latest change', () => {
  const found = noteCandidates(sources(), all);
  assert.deepEqual(found.map(item => [item.recording.id, item.content().updated]), [[two.id, at(1)], [one.id, at(5)]], 'nothing to read, nothing to export');
  assert.deepEqual(found[1].content(), { id: one.id, recordedAt: Date.UTC(2026, 11, 23, 10) / 1000, seconds: 60, updated: at(5), title: 'Plans',
    summary: 'Gist.\n\nTo-dos:\n- Call Jon', speakers: ['Katrin', ''], lines: [{ text: 'Hello.', start: 0, speaker: 0 }, { text: 'Fine.', start: 1.5, speaker: 1 }] });
  assert.equal(recordingLink(one.id), 'openpocket://recordings/2026-12-23%2F20261223100000');
});

test('recordings nobody needs are left out, and a note waits for the summary that is being written', () => {
  assert.deepEqual(noteCandidates(sources(), { ...all, skip: () => true }).map(item => item.recording.id), [one.id], 'one with a summary always counts');
  assert.deepEqual(noteCandidates(sources(), { ...all, waits: () => true }).map(item => item.recording.id), [one.id]);
});

function harness(initial: Partial<ExportRecords> = {}) {
  const vault: ExportFolder = { bookmark: 'b1', name: 'Vault', path: '/Vault', vault: true };
  let stored: ExportRecords = structuredClone({ ...NO_EXPORT, ...initial });
  let picked: ExportFolder | null = vault;
  let access: RemindersAccess = 'granted';
  const reminders: { title: string; note: string; link: string; list: string | null }[] = [];
  const written: { id: string; known: boolean; audio: boolean }[] = [];
  /** `during`: what happens while a note is being written. */
  const control = { outcome: (_id: string): NoteOutcome | Error => 'written', open: (): void => {}, folder: vault,
    during: async (): Promise<unknown> => undefined };
  const native: NativeExport = {
    pickFolder: async () => picked,
    open: async bookmark => { control.open(); return { ...control.folder, bookmark }; },
    write: async (note, known, audioUri) => {
      const { id } = JSON.parse(note) as NoteContent;
      const outcome = control.outcome(id);
      if (outcome instanceof Error) throw outcome;
      written.push({ id, known, audio: audioUri !== null });
      await control.during();
      return outcome;
    },
    close: async () => {},
    remindersAccess: () => access, askReminders: async () => true, reminderLists: async () => [],
    reminderTitles: async link => reminders.filter(item => item.link === link).map(item => item.title),
    addReminders: async (todos, note, link, list) => { for (const todo of todos) reminders.push({ title: todo.text, note, link, list }); },
  };
  const client = createExportController({ load: async () => structuredClone(stored), save: async value => { stored = structuredClone(value); },
    native: () => native, describe: (_recording, title) => `From “${title}”`, onError: () => {} });
  return { client, control, written, reminders, stored: () => stored, vault,
    pick: (folder: ExportFolder | null) => { picked = folder; if (folder) control.folder = folder; }, allow: (value: RemindersAccess) => { access = value; } };
}

test('choosing a folder exports everything once, then only what changed', async () => {
  const { client, written, stored } = harness();
  await client.load();
  const candidates = noteCandidates(sources(), all);
  await client.run(candidates);
  assert.equal(written.length, 0, 'nothing leaves the app before a folder was chosen');
  assert.equal(await client.chooseFolder(), true);
  await client.run(candidates);
  assert.deepEqual(written.map(item => [item.id, item.known]), [[two.id, false], [one.id, false]]);
  await client.run(candidates);
  assert.equal(written.length, 2);
  const changed = sources();
  changed.summaries[recordingKey(one)].updatedAt = at(9);
  await client.run(noteCandidates(changed, all));
  assert.deepEqual(written[2], { id: one.id, known: true, audio: false });
  await client.run(noteCandidates(changed, all));
  assert.equal(written.length, 3);
  await client.setAudio(true);
  await client.run(noteCandidates(changed, all));
  assert.deepEqual(written.slice(3), [{ id: two.id, known: true, audio: true }, { id: one.id, known: true, audio: true }]);
  await client.run(noteCandidates(changed, all));
  assert.equal(written.length, 5);
  assert.deepEqual(Object.keys(stored().exported).sort(), [one.id, two.id]);
});

test('a transcript that carries an older date than the person’s notes still reaches the note', async () => {
  const { client, written } = harness();
  await client.load();
  await client.chooseFolder();
  const { transcripts, ...rest } = sources();
  const noted = { ...rest, transcripts: {}, summaries: {},
    notes: { [recordingKey(one)]: { recordingKey: recordingKey(one), text: 'Mine', updatedAt: at(9), revision: 'r' } } };
  await client.run(noteCandidates(noted, all));
  const later = noteCandidates({ ...noted, transcripts: { [recordingKey(one)]: transcripts[recordingKey(one)] } }, all);
  assert.equal(later[0].content().updated, at(9));
  await client.run(later);
  assert.deepEqual(written.map(item => [item.id, item.known]), [[one.id, false], [one.id, true]]);
});

test('the same folder chosen again keeps what is known about it, another one starts over', async () => {
  const { client, written, pick, vault } = harness();
  await client.load();
  await client.chooseFolder();
  const candidates = noteCandidates(sources(), all);
  await client.run(candidates);
  await client.stop();
  assert.equal(client.snapshot().folder, null);
  await client.chooseFolder();
  await client.run(candidates);
  assert.equal(written.length, 2, 'notes the person deleted there don’t come back');
  pick({ ...vault, bookmark: 'b2', path: '/Other' });
  await client.chooseFolder();
  await client.run(candidates);
  assert.deepEqual(written.slice(2).map(item => item.known), [false, false]);
  pick(null);
  assert.equal(await client.chooseFolder(), false, 'closing the folder list changes nothing');
  assert.equal(client.snapshot().folder?.path, '/Other');
});

test('a folder that was renamed stays the chosen one', async () => {
  const { client, control, written, pick, vault, stored } = harness();
  await client.load();
  await client.chooseFolder();
  const candidates = noteCandidates(sources(), all);
  await client.run(candidates);
  control.folder = { ...vault, name: 'Renamed', path: '/Renamed' };
  const later = (version: string) => candidates.map(item => ({ ...item, version }));
  await client.run(later('second'));
  await client.run(later('third'));
  assert.equal(written.length, 6, 'every change still arrives');
  assert.deepEqual([client.snapshot().folder?.name, stored().path], ['Renamed', '/Renamed']);
  pick(control.folder);
  await client.chooseFolder();
  await client.run(later('third'));
  assert.equal(written.length, 6);
});

test('writing never counts as choosing a folder, choosing the same one again does', async () => {
  const { client, control, vault } = harness();
  await client.load();
  const chosen: number[] = [];
  client.subscribe(() => { chosen.push(client.snapshot().chosen); });
  await client.chooseFolder();
  const candidates = noteCandidates(sources(), all);
  chosen.length = 0;
  // Every run learns where the folder is now. That alone may not start the next run, or it would never end.
  control.folder = { ...vault, name: 'Renamed', path: '/Renamed' };
  await client.run(candidates);
  await client.run(candidates.map(item => ({ ...item, version: 'later' })));
  assert.deepEqual([...new Set(chosen)], [1]);
  await client.chooseFolder();
  assert.equal(client.snapshot().chosen, 2, 'the way to try again after a problem');
});

test('a note written into the last folder is still due in the one chosen meanwhile', async () => {
  const { client, control, written, stored, pick, vault } = harness();
  await client.load();
  await client.chooseFolder();
  const candidates = noteCandidates(sources(), all);
  let choice: Promise<boolean> | undefined;
  control.during = () => {
    control.during = async () => {};
    pick({ ...vault, bookmark: 'b2', path: '/Other' });
    choice = client.chooseFolder();
    return choice;
  };
  await client.run(candidates);
  assert.equal(await choice, true);
  assert.deepEqual([written.map(item => item.id), stored().exported], [[two.id], {}], 'the rest stays out of the old one');
  await client.run(candidates);
  assert.deepEqual(written.slice(1).map(item => [item.id, item.known]), [[two.id, false], [one.id, false]]);
});

test('audio turned on during a run reaches the notes that were written before and after it', async () => {
  const { client, control, written, stored } = harness();
  await client.load();
  await client.chooseFolder();
  const candidates = noteCandidates(sources(), all);
  control.during = async () => { control.during = async () => {}; await client.setAudio(true); };
  await client.run(candidates);
  assert.deepEqual(written.map(item => [item.id, item.audio]), [[two.id, false], [one.id, true]]);
  assert.equal(stored().exported[two.id], '');
  await client.run(candidates);
  assert.deepEqual(written.slice(2), [{ id: two.id, known: true, audio: true }]);
});

test('a failed or waiting note is tried again, and a folder that is gone says so', async () => {
  const { client, control, written } = harness();
  await client.load();
  await client.chooseFolder();
  const candidates = noteCandidates(sources(), all);
  control.outcome = id => id === one.id ? new Error('disk full') : 'waiting';
  await client.run(candidates);
  assert.match(client.snapshot().error!, /^One note could not be written/);
  assert.equal(client.snapshot().waiting, 1);
  control.outcome = () => 'written';
  written.length = 0;
  await client.run(candidates);
  assert.deepEqual(written.map(item => [item.id, item.known]), [[two.id, false], [one.id, false]]);
  assert.deepEqual([client.snapshot().error, client.snapshot().waiting, client.snapshot().progress], [null, 0, null]);
  control.open = () => { throw new Error('The folder can’t be opened any more.'); };
  await client.run(candidates.map(item => ({ ...item, version: 'later' })));
  assert.equal(client.snapshot().error, 'The folder can’t be opened any more.');
});

test('to-dos of a new summary go to Reminders once, and only when that is on and allowed', async () => {
  const { client, reminders, allow } = harness();
  await client.load();
  const summary = sources().summaries[recordingKey(one)];
  await client.addAutomatically(one, summary);
  assert.equal(reminders.length, 0);
  await client.setAutoReminders(true);
  allow('denied');
  await client.addAutomatically(one, summary);
  assert.equal(reminders.length, 0);
  allow('granted');
  await client.setList({ id: 'work', title: 'Work' });
  await client.addAutomatically(one, summary);
  assert.deepEqual(reminders, [{ title: 'Call Jon', note: 'From “Plans”', link: recordingLink(one.id), list: 'work' }]);
  await client.addAutomatically(one, { ...summary, summary: 'Gist.\n\nTo-dos:\n- Phone Jon' });
  assert.equal(reminders.length, 1, 'a rewritten summary doesn’t add its to-dos again');
  assert.deepEqual(await client.inReminders(one.id), ['Call Jon']);
});

test('saved export settings are validated', () => {
  assert.deepEqual(parseExport(null), NO_EXPORT);
  assert.deepEqual(parseExport({ folder: { name: 'x' }, exported: { a: 'b', c: 3 }, audio: 'yes', list: { id: 'l' } }), { ...NO_EXPORT, exported: { a: 'b' } });
});
