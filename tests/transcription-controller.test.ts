import assert from 'node:assert/strict';
import test from 'node:test';
import { createTranscriptionController } from '../src/lib/transcription/controller';
import { parseTranscriptionCredentials, parseTranscripts, recordingKey } from '../src/lib/transcription/state';
import type { TranscriptionCredentials, TranscriptEntry } from '../src/lib/transcription/state';
import { activeCorrections, type StoredCorrection } from '../src/lib/transcription/corrections';
import type { TranscribeOptions, TranscriptionResult } from '../src/lib/transcription/types';
import type { LocalRecording } from '../src/lib/pocket/types';
import { TranscriptionError } from '../src/lib/transcription/request';

const recording: LocalRecording = {
  id: '2026-10-23/20261023120000', date: '2026-10-23', timestamp: '20261023120000', durationSeconds: 120,
  uri: 'file:///container/Documents/recordings/example.mp3', bytes: 1234,
  transport: 'bluetooth', downloadedAt: '2026-10-23T12:00:00Z',
};

function fixture() {
  let storedCredentials: TranscriptionCredentials = { selectedProvider: 'openai', keys: { openai: 'synthetic-private-key' } };
  let storedEntries: Record<string, TranscriptEntry> = {};
  let failCredentials = false;
  let failEntries = false;
  let failLoad = false;
  let fileMissing = false;
  let storedCorrections: StoredCorrection[] = [];
  const calls: TranscribeOptions[] = [];
  const secrets = new Set<string>();
  let work: (options: TranscribeOptions) => Promise<TranscriptionResult> = async () => ({ text: 'A test transcript.', model: 'test-model' });
  const create = () => createTranscriptionController({
    loadCredentials: async () => structuredClone(storedCredentials),
    loadCorrections: async () => structuredClone(storedCorrections), saveCorrections: async value => { storedCorrections = structuredClone(value); },
    listModels: async () => [],
    saveCredentials: async value => { if (failCredentials) throw new Error('secret provider error'); storedCredentials = structuredClone(value); },
    loadEntries: async () => { if (failLoad) throw new Error('corrupt'); return structuredClone(storedEntries); },
    saveEntries: async value => { if (failEntries) throw new Error('full'); storedEntries = structuredClone(value); },
    checkRecording: () => { if (fileMissing) throw new Error('file details'); },
    registerSecret: key => { secrets.add(key); return () => { secrets.delete(key); }; },
    transcribe: async options => { calls.push(options); return work(options); },
  });
  return { create, calls, secrets, getCredentials: () => storedCredentials, getEntries: () => storedEntries, getCorrections: () => storedCorrections,
    setWork: (value: typeof work) => { work = value; },
    failCredentials: (value: boolean) => { failCredentials = value; },
    failEntries: (value: boolean) => { failEntries = value; },
    failLoad: () => { failLoad = true; }, fileMissing: () => { fileMissing = true; } };
}

test('BYOK mutations remain independent, private, and do not upload audio', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  assert.equal(await client.saveKey('groq', '  another-private-key  '), true);
  assert.equal(f.getCredentials().keys.groq, 'another-private-key');
  assert.deepEqual(client.snapshot().savedProviders, ['openai', 'groq']);
  assert.equal(JSON.stringify(client.snapshot()).includes('private-key'), false);
  await client.removeKey('openai');
  assert.deepEqual(client.snapshot().savedProviders, ['groq']);
  assert.equal(f.calls.length, 0);
  f.failCredentials(true);
  assert.equal(await client.saveKey('groq', 'replacement-key'), false);
  assert.equal(f.getCredentials().keys.groq, 'another-private-key');
  assert.equal(client.snapshot().error?.includes('secret provider error'), false);
  assert.equal(await client.saveKey('groq', 'invalid\nkey'), false);
});

test('preflight key, exact-file, and provider limits stop all uploads', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  await client.selectProvider('deepgram');
  await client.start(recording);
  assert.match(client.snapshot().error!, /Deepgram API key/);
  await client.selectProvider('openai');
  await client.start(recording, 'groq');
  assert.match(client.snapshot().error!, /provider changed/);
  await client.start({ ...recording, bytes: 500_000_001 });
  assert.match(client.snapshot().error!, /upload limit/);
  f.fileMissing(); await client.start(recording);
  assert.match(client.snapshot().error!, /missing or has changed/);
  assert.equal(f.calls.length, 0);
  assert.deepEqual(f.getEntries(), {});
});

test('duplicate starts and settings changes are blocked while one request is active', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  let resolve!: (result: TranscriptionResult) => void;
  let started!: () => void;
  const waiting = new Promise<void>(r => { started = r; });
  f.setWork(() => { started(); return new Promise(r => { resolve = r; }); });
  const first = client.start(recording); await waiting;
  await assert.rejects(client.mergeTranscript(recording, {
    schema: 1, kind: 'transcript', provider: 'openai', model: 'gpt-transcribe',
    text: 'Cloud text must wait', updatedAt: '2026-10-23T12:00:00.000Z',
  }), /busy/);
  await client.start(recording); await client.start({ ...recording, id: 'another' });
  await client.removeKey('openai'); await client.selectProvider('groq');
  assert.equal(f.calls.length, 1);
  assert.equal(f.getCredentials().selectedProvider, 'openai');
  assert.ok(f.getCredentials().keys.openai);
  assert.equal(f.getEntries()[recordingKey(recording)].status, 'pending');
  resolve({ text: 'Result', model: 'test' }); await first;
  assert.equal(client.snapshot().entries[recordingKey(recording)].text, 'Result');
  await client.start(recording); assert.equal(f.calls.length, 1);
});

test('interrupted AssemblyAI resumes its original provider job after restart and settings changes', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  await client.saveKey('assemblyai', 'assembly-key');
  f.setWork(async options => { await options.onJob('saved-job'); throw new TranscriptionError('network'); });
  await client.start(recording);
  assert.equal(f.getEntries()[recordingKey(recording)].jobId, 'saved-job');
  const restarted = f.create(); await restarted.load(); await restarted.selectProvider('openai');
  f.setWork(async options => {
    assert.equal(options.jobId, 'saved-job'); assert.equal(options.provider, 'assemblyai');
    assert.equal(options.key, 'assembly-key');
    return { text: 'Recovered result', model: 'universal-3-5-pro' };
  });
  await restarted.start(recording);
  assert.equal(f.calls.length, 2);
  assert.equal(restarted.snapshot().entries[recordingKey(recording)].text, 'Recovered result');
});

test('accepted job stays in memory on storage failure and must be saved before resume', async () => {
  const f = fixture(); const client = f.create(); await client.load(); await client.saveKey('assemblyai', 'key');
  f.setWork(async options => {
    f.failEntries(true);
    try { await options.onJob('accepted-job'); } catch { throw new TranscriptionError('persist-job'); }
    throw new Error('unreachable');
  });
  await client.start(recording);
  assert.equal(client.snapshot().entries[recordingKey(recording)].jobId, 'accepted-job');
  await client.start(recording); assert.equal(f.calls.length, 1);
  f.failEntries(false);
  f.setWork(async options => {
    assert.equal(options.jobId, 'accepted-job');
    assert.equal(f.getEntries()[recordingKey(recording)].jobId, 'accepted-job');
    return { text: 'Recovered', model: 'test' };
  });
  await client.start(recording); assert.equal(f.calls.length, 2);
});

test('completed transcript remains viewable after save failure and saving again makes no API call', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  f.setWork(async () => { f.failEntries(true); return { text: 'Keep this result', model: 'test' }; });
  await client.start(recording);
  const entry = client.snapshot().entries[recordingKey(recording)];
  assert.equal(entry.status, 'complete'); assert.equal(entry.text, 'Keep this result'); assert.equal(entry.unsaved, true);
  f.failEntries(false); await client.start(recording);
  assert.equal(f.calls.length, 1); assert.equal(client.snapshot().entries[recordingKey(recording)].unsaved, false);
  assert.equal(f.getEntries()[recordingKey(recording)].text, 'Keep this result');
});

test('load or intent-publication failures prevent billable work', async () => {
  const f = fixture(); f.failLoad(); const client = f.create(); await client.load(); await client.start(recording);
  assert.equal(f.calls.length, 0);
  const g = fixture(); const other = g.create(); await other.load(); g.failEntries(true); await other.start(recording);
  assert.equal(g.calls.length, 0);
});

test('cancel is forwarded once and no request automatically retries', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  let started!: () => void; const waiting = new Promise<void>(r => { started = r; });
  f.setWork(options => new Promise((_resolve, reject) => {
    options.signal.addEventListener('abort', () => reject(new TranscriptionError('cancelled')), { once: true }); started();
  }));
  const work = client.start(recording); await waiting; client.cancel(); client.cancel(); await work;
  assert.equal(f.calls.length, 1); assert.equal(client.snapshot().active, null);
  assert.match(client.snapshot().error!, /may still process and charge/);
});

test('identity follows the exact local copy across container changes; parsers reject unsafe state', () => {
  assert.equal(recordingKey(recording), recordingKey({ ...recording, uri: recording.uri.replace('container', 'new-container') }));
  assert.notEqual(recordingKey(recording), recordingKey({ ...recording, bytes: 1235 }));
  assert.notEqual(recordingKey(recording), recordingKey({ ...recording, uri: recording.uri.replace('example', 'replacement') }));
  assert.throws(() => parseTranscriptionCredentials('{"selectedProvider":"other","keys":{}}'));
  assert.throws(() => parseTranscriptionCredentials('{"selectedProvider":"groq","keys":{"groq":"bad\\nkey"}}'));
  const entry = { recordingKey: recordingKey(recording), provider: 'assemblyai', status: 'pending', jobId: 'id', updatedAt: new Date().toISOString() };
  assert.equal(Object.keys(parseTranscripts([entry])).length, 1);
  assert.throws(() => parseTranscripts([{ ...entry, jobId: '../escape' }]));
  assert.throws(() => parseTranscripts([{ ...entry, provider: 'openai' }]));
  assert.throws(() => parseTranscripts([{ ...entry, status: 'complete' }]));
});

test('an edited transcript keeps its times, is always newer, and survives a restart', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  f.setWork(async () => ({ text: 'Hello there.\nHi, Katrin.', marks: [0, 900, 0, 1200, 2000, 1], speakers: ['', ''], model: 'test-model' }));
  await client.start(recording);
  const key = recordingKey(recording);
  const first = client.snapshot().entries[key];
  assert.deepEqual(first.marks, [0, 900, 0, 1200, 2000, 1]);
  assert.equal(await client.setTranscript(recording, { text: 'Hello there.\nHi, Kathrin.', marks: first.marks, speakers: ['Mia', ''] }), true);
  const edited = client.snapshot().entries[key];
  assert.ok(Date.parse(edited.updatedAt) > Date.parse(first.updatedAt));
  assert.equal(edited.provider, 'openai');
  const restarted = f.create(); await restarted.load();
  assert.deepEqual(restarted.snapshot().entries[key], edited);
  // Times that don't fit the text are dropped when loading; the words stay.
  const { marks: _marks, speakers: _speakers, ...plain } = edited;
  assert.deepEqual(parseTranscripts([{ ...edited, marks: [1, 2, 3] }])[key], plain);
});

test('text from another app needs no API key, and a failed save keeps what was there', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  const key = recordingKey(recording);
  assert.equal(await client.setTranscript(recording, { text: 'Pasted.' }, { source: 'other', model: 'Pasted text' }), true);
  assert.equal(f.calls.length, 0);
  assert.equal(f.getEntries()[key].provider, 'other');
  f.failEntries(true);
  assert.equal(await client.setTranscript(recording, { text: 'Lost edit.' }), false);
  assert.equal(client.snapshot().entries[key].text, 'Pasted.');
  assert.match(client.snapshot().error!, /Free some storage/);
  f.failEntries(false);
  assert.equal(await client.setTranscript(recording, { text: 'Saved edit.' }), true);
  assert.equal(client.snapshot().error, null);
});

test('an edit made while another recording finishes loses neither', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  const other = { ...recording, id: '2026-10-24/20261024120000', uri: 'file:///container/Documents/recordings/other.mp3' };
  let finish: (value: TranscriptionResult) => void = () => {};
  f.setWork(() => new Promise(resolve => { finish = resolve; }));
  const running = client.start(recording);
  await new Promise(resolve => setTimeout(resolve, 5));
  await Promise.all([client.setTranscript(other, { text: 'Edited meanwhile.' }), (async () => { finish({ text: 'Finished.', model: 'm' }); await running; })()]);
  assert.equal(f.getEntries()[recordingKey(other)].text, 'Edited meanwhile.');
  assert.equal(f.getEntries()[recordingKey(recording)].text, 'Finished.');
  // The recording being transcribed can't be edited at the same time.
  f.setWork(() => new Promise(resolve => { finish = resolve; }));
  const again = client.start(other, undefined, 'again');
  await new Promise(resolve => setTimeout(resolve, 5));
  assert.equal(await client.setTranscript(other, { text: 'Too early.' }), false);
  finish({ text: 'New version.', model: 'm' });
  await again;
  assert.equal(f.getEntries()[recordingKey(other)].text, 'New version.');
});

test('transcribing again keeps the old transcript until the new one is there', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  await client.start(recording);
  const key = recordingKey(recording);
  const first = f.getEntries()[key];
  f.setWork(async () => { throw new TranscriptionError('provider-unavailable'); });
  await client.start(recording, 'openai', 'again');
  assert.deepEqual(f.getEntries()[key], first);
  assert.match(client.snapshot().error!, /unavailable/);
  f.setWork(async () => ({ text: 'With times.', marks: [0, 500, -1], model: 'test-model' }));
  await client.start(recording, 'openai', 'again');
  assert.deepEqual(f.getEntries()[key].marks, [0, 500, -1]);
  // Words never give way to nothing.
  f.setWork(async () => ({ text: ' \n', model: 'test-model' }));
  await client.start(recording, 'openai', 'again');
  assert.equal(f.getEntries()[key].text, 'With times.');
  assert.equal(client.snapshot().error, 'OpenAI found no words this time, so the transcript stays as it was.');
});

test('a word fixed everywhere changes every transcript and new ones, and corrections follow each other', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  const other = { ...recording, id: '2026-10-24/20261024120000', uri: 'file:///container/Documents/recordings/other.mp3' };
  await client.setTranscript(recording, { text: 'Katrin met Katrin.', marks: [0, 900, -1] });
  await client.setTranscript(other, { text: 'Nothing here about Katrineholm.' });
  assert.equal(await client.correctEverywhere({ wrong: 'Katrin', right: 'Kathrin' }), true);
  const { entries } = client.snapshot();
  assert.equal(entries[recordingKey(recording)].text, 'Kathrin met Kathrin.');
  assert.deepEqual(entries[recordingKey(recording)].marks, [0, 900, -1]);
  assert.equal(entries[recordingKey(other)].text, 'Nothing here about Katrineholm.');
  const third = { ...recording, id: '2026-10-25/20261025120000', uri: 'file:///container/Documents/recordings/third.mp3' };
  f.setWork(async () => ({ text: 'Is Katrin coming?', model: 'm' }));
  await client.start(third);
  assert.equal(client.snapshot().entries[recordingKey(third)].text, 'Is Kathrin coming?');
  await client.correctEverywhere({ wrong: 'Kathrin', right: 'Catrin' });
  const active = () => activeCorrections(f.getCorrections()).sort((a, b) => a.wrong.localeCompare(b.wrong));
  assert.deepEqual(active(), [{ wrong: 'Kathrin', right: 'Catrin' }, { wrong: 'Katrin', right: 'Catrin' }]);
  // Changing a word back must not have it corrected again.
  await client.correctEverywhere({ wrong: 'Catrin', right: 'Katrin' });
  assert.deepEqual(active(), [{ wrong: 'Catrin', right: 'Katrin' }, { wrong: 'Kathrin', right: 'Katrin' }]);
  await client.removeCorrection('Catrin');
  assert.deepEqual(active(), [{ wrong: 'Kathrin', right: 'Katrin' }]);
  // A removal is kept, so a device that still has the correction removes it too, and a later decision wins.
  assert.equal(f.getCorrections().find(item => item.wrong === 'Catrin')?.right, null);
  await client.adoptCorrections([{ wrong: 'Catrin', right: 'Katrin', updatedAt: '2026-01-01T00:00:00.000Z' }]);
  assert.deepEqual(active(), [{ wrong: 'Kathrin', right: 'Katrin' }]);
  await client.adoptCorrections([{ wrong: 'catrin', right: 'Cathrin', updatedAt: '2099-01-01T00:00:00.000Z' }]);
  assert.deepEqual(active(), [{ wrong: 'catrin', right: 'Cathrin' }, { wrong: 'Kathrin', right: 'Katrin' }]);
});

test('transcripts of deleted recordings are dropped, except one that is still being transcribed', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  const other = { ...recording, id: '2026-10-24/20261024120000', uri: 'file:///container/Documents/recordings/other.mp3' };
  await client.setTranscript(recording, { text: 'One.' });
  await client.setTranscript(other, { text: 'Two.' });
  await client.forget(new Set([recording.id, 'unknown']));
  assert.deepEqual(Object.keys(f.getEntries()), [recordingKey(other)]);
  let finish = () => {};
  f.setWork(() => new Promise(resolve => { finish = () => resolve({ text: 'Three.', model: 'm' }); }));
  const running = client.start(recording);
  await new Promise(resolve => setImmediate(resolve));
  await client.forget(new Set([recording.id]));
  assert.equal(client.snapshot().entries[recordingKey(recording)].status, 'pending');
  finish(); await running;
  await client.forget(new Set([recording.id]));
  assert.deepEqual(Object.keys(f.getEntries()), [recordingKey(other)]);
});

test('speakers follow the provider unless the person chose otherwise', async () => {
  const f = fixture(); const client = f.create(); await client.load();
  const recordingNumber = (day: number) => ({ ...recording, id: `2026-10-${day}/202610${day}120000`, uri: `file:///container/Documents/recordings/r${day}.mp3` });
  await client.saveKey('elevenlabs', 'key-one'); await client.start(recordingNumber(11));
  await client.saveKey('deepgram', 'key-two'); await client.start(recordingNumber(12));
  await client.setSpeakers('deepgram', true); await client.start(recordingNumber(13));
  assert.equal(client.snapshot().speakers, true);
  await client.selectProvider('openai'); await client.start(recordingNumber(14));
  assert.deepEqual(f.calls.map(call => call.speakers), [true, false, true, false]);
  assert.deepEqual(f.getCredentials().speakers, { deepgram: true });
});
