import assert from 'node:assert/strict';
import test from 'node:test';
import type { LocalRecording } from '../src/lib/pocket/types';
import { createTranscriptionController } from '../src/lib/transcription/controller';
import type { StoredCorrection } from '../src/lib/transcription/corrections';
import { collectTexts, shelf, type ShortcutText } from '../src/lib/transcription/shortcuts';
import { recordingKey, type TranscriptEntry } from '../src/lib/transcription/state';

const recording = (day: number, more: Partial<LocalRecording> = {}): LocalRecording => ({
  id: `2026-12-${day}/202612${day}120000`, date: `2026-12-${day}`, timestamp: `202612${day}120000`, durationSeconds: 120,
  uri: `file:///Documents/recordings/${day}.mp3`, bytes: 1000 + day, transport: 'bluetooth', downloadedAt: '2026-12-23T12:00:00Z', ...more,
});

async function fixture(entries: Record<string, TranscriptEntry> = {}, corrections: StoredCorrection[] = []) {
  let stored = entries;
  const client = createTranscriptionController({
    loadCredentials: async () => ({ selectedProvider: 'openai', keys: {} }), saveCredentials: async () => {},
    loadCorrections: async () => corrections, saveCorrections: async () => {},
    loadEntries: async () => stored, saveEntries: async value => { stored = structuredClone(value); },
    listModels: async () => [], checkRecording: () => {}, registerSecret: () => () => {},
    transcribe: async () => { throw new Error('No provider is needed.'); },
  });
  await client.load();
  const desk = new Map<string, ShortcutText>();
  const collect = async (library: LocalRecording[], ...texts: ShortcutText[]) => {
    for (const text of texts) desk.set(text.name, text);
    await collectTexts([...desk.values()], library, new Set(['deleted']), { adopt: client.adoptText, done: async name => { desk.delete(name); } });
    return [...desk.keys()];
  };
  return { client, collect, entry: (of: LocalRecording) => client.snapshot().entries[recordingKey(of)] };
}
const text = (id: string, more: Partial<ShortcutText> = {}): ShortcutText =>
  ({ name: `${id}.json`, id, text: 'Hello Katrin.', transcript: null, savedAt: Date.parse('2026-12-22T10:00:00Z'), ...more });
const complete = (of: LocalRecording, words: string, updatedAt: string): TranscriptEntry =>
  ({ recordingKey: recordingKey(of), provider: 'openai', status: 'complete', text: words, model: 'gpt-transcribe', updatedAt });

test('Shortcuts gets one copy of each recording and knows which transcript it has', () => {
  const [first, second] = [recording(20), recording(21)];
  const copy = { ...second, uri: 'file:///Documents/recordings/icloud.mp3', transport: 'icloud' as const, downloadedAt: '2026-12-23T13:00:00Z' };
  const library = [first, second, copy, recording(22, { textOnly: 'a'.repeat(64) }), recording(23, { durationSeconds: 2 })];
  const job: TranscriptEntry = { recordingKey: recordingKey(first), provider: 'assemblyai', status: 'pending', jobId: 'job', updatedAt: '2026-12-20T12:00:00.000Z' };
  assert.deepEqual(shelf(library, { [job.recordingKey]: job, [recordingKey(copy)]: complete(copy, 'Hi.', '2026-12-21T12:00:01.000Z') }, new Set()), [
    { id: first.id, file: '20.mp3', transcript: 'pending' }, { id: copy.id, file: 'icloud.mp3', transcript: '2026-12-21T12:00:01.000Z' }]);
  // A transcription that failed leaves the recording to Shortcuts.
  const failed: TranscriptEntry = { ...job, status: 'error', errorCode: 'job-failed' };
  assert.equal(shelf([first], { [job.recordingKey]: failed }, new Set())[0].transcript, null);
});

test('a first text carries the time of the recording, so a transcript corrected elsewhere wins', async () => {
  const [first, unknown] = [recording(20), recording(21)];
  const f = await fixture({}, [{ wrong: 'Katrin', right: 'Kathrin', updatedAt: '2026-12-01T00:00:00.000Z' }]);
  assert.deepEqual(await f.collect([first], text(first.id), text(unknown.id), text('deleted'), text(first.id, { name: 'empty.json', text: ' ' })), [`${unknown.id}.json`],
    'a recording that is still to arrive keeps its text');
  assert.deepEqual(f.entry(first), { recordingKey: recordingKey(first), provider: 'other', model: 'Shortcuts', status: 'complete',
    text: 'Hello Kathrin.', updatedAt: '2026-12-20T12:00:01.000Z' });
});

test('a text replaces the transcript its shortcut knew, and nothing that came later', async () => {
  const one = recording(20);
  const known = '2026-12-21T08:00:00.000Z';
  const f = await fixture({ [recordingKey(one)]: complete(one, 'Old words.', known) });
  assert.deepEqual(await f.collect([one], text(one.id)), [], 'made before there was one');
  assert.equal(f.entry(one).text, 'Old words.');
  assert.deepEqual(await f.collect([one], text(one.id, { transcript: known })), []);
  assert.deepEqual([f.entry(one).text, f.entry(one).updatedAt], ['Hello Katrin.', '2026-12-22T10:00:00.000Z']);
  assert.equal(await f.client.setTranscript(one, { text: 'Corrected by hand.' }), true);
  assert.deepEqual(await f.collect([one], text(one.id, { transcript: '2026-12-22T10:00:00.000Z', savedAt: Date.now() + 60_000 })), []);
  assert.equal(f.entry(one).text, 'Corrected by hand.');
});

test('a text waits for a paid transcription and is dropped when it can never be read again', async () => {
  const [one, two] = [recording(20), recording(21)];
  const job: TranscriptEntry = { recordingKey: recordingKey(one), provider: 'assemblyai', status: 'pending', jobId: 'job', updatedAt: '2026-12-20T12:00:00.000Z' };
  const f = await fixture({ [recordingKey(one)]: job });
  assert.deepEqual(await f.collect([one, two], text(one.id), text(two.id, { text: 'a '.repeat(1_100_000) })), [`${one.id}.json`]);
  assert.equal(f.entry(one).jobId, 'job');
  assert.equal(f.entry(two), undefined);
  assert.equal(await f.client.setTranscript(two, { text: 'a'.repeat(2_000_001) }), false);
  assert.match(f.client.snapshot().error!, /too long/);
  assert.equal(f.entry(two), undefined);
});
