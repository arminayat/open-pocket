import assert from 'node:assert/strict';
import test from 'node:test';
import type { LocalRecording } from '../src/lib/pocket/types';
import { untranscribed, waitingNow } from '../src/lib/transcription/auto';
import { createTranscriptionController } from '../src/lib/transcription/controller';
import { TranscriptionError } from '../src/lib/transcription/request';
import { parseTranscriptionCredentials, recordingKey, type TranscriptionCredentials } from '../src/lib/transcription/state';
import type { TranscribeOptions } from '../src/lib/transcription/types';

const key = 'synthetic-private-key';
function recording(timestamp: string, extra: Partial<LocalRecording> = {}): LocalRecording {
  const date = `${timestamp.slice(0, 4)}-${timestamp.slice(4, 6)}-${timestamp.slice(6, 8)}`;
  return { id: `${date}/${timestamp}`, date, timestamp, durationSeconds: 8, uri: `file:///Documents/recordings/${timestamp}.mp3`,
    bytes: 1000, transport: 'bluetooth', downloadedAt: '2026-10-29T13:50:00.000Z', ...extra };
}

const all = { imports: () => true, skip: () => false };

test('candidates are the newest untranscribed copies; iCloud imports only when nothing else has or makes their transcript', () => {
  const older = recording('20261028100000');
  const newer = recording('20261029100000');
  const newerCopy = { ...newer, uri: 'file:///Documents/recordings/copy.mp3', downloadedAt: '2026-10-30T00:00:00.000Z' };
  const imported = recording('20261030100000', { transport: 'icloud' });
  const done = recording('20261027100000');
  const entries = { [recordingKey(done)]: { recordingKey: recordingKey(done), provider: 'groq' as const, status: 'complete' as const,
    text: 'Hi.', model: 'whisper-large-v3', updatedAt: '2026-10-29T13:50:00.000Z' } };
  const library = [older, done, newer, newerCopy, imported];
  assert.deepEqual(untranscribed(library, entries, { ...all, imports: () => false }), [newerCopy, older]);
  assert.deepEqual(untranscribed([imported, recording('20261030110000', { transport: 'icloud' })], entries, { ...all, imports: item => item.id === imported.id }), [imported]);
  assert.deepEqual(untranscribed(library, entries, all), [imported, newerCopy, older]);
  assert.deepEqual(untranscribed(library, entries, { ...all, skip: item => item.id === imported.id }), [newerCopy, older]);
  assert.deepEqual(untranscribed([{ ...older, textOnly: 'a'.repeat(64) }], entries, all), []);
});

function harness(initial: TranscriptionCredentials) {
  let stored = structuredClone(initial);
  const sent: TranscribeOptions[] = [];
  let fail = false;
  const client = createTranscriptionController({
    loadCredentials: async () => structuredClone(stored), saveCredentials: async value => { stored = structuredClone(value); },
    loadEntries: async () => ({}), saveEntries: async () => {}, registerSecret: () => () => {}, listModels: async () => [],
    loadCorrections: async () => [], saveCorrections: async () => {},
    checkRecording: item => { if (item.uri.includes('missing')) throw new Error('missing'); },
    transcribe: async options => {
      sent.push(options);
      if (fail) throw new TranscriptionError('provider-unavailable');
      return { text: 'Hi.', model: options.model! };
    },
  });
  return { client, sent, stored: () => stored, failNext: (value: boolean) => { fail = value; } };
}

test('automatic transcription needs consent for the selected provider and runs one recording at a time', async () => {
  const library = [recording('20261028100000'), recording('20261029100000')];
  const { client, sent, stored } = harness({ selectedProvider: 'groq', keys: { groq: key } });
  await client.load();
  await client.autoTranscribe(library, all);
  assert.equal(sent.length, 0);
  await client.setAutoTranscribe(true);
  assert.equal(stored().autoTranscribe, 'groq');
  assert.equal(client.snapshot().autoTranscribe, true);
  await client.autoTranscribe(library, all);
  await client.autoTranscribe(library, all);
  await client.autoTranscribe(library, all);
  assert.deepEqual(sent.map(item => item.uri), [library[1].uri, library[0].uri]);
  assert.equal(Object.values(client.snapshot().entries).every(entry => entry.status === 'complete'), true);
  // Consent does not carry over to another provider.
  await client.selectProvider('openai');
  assert.equal(client.snapshot().autoTranscribe, false);
  assert.equal(parseTranscriptionCredentials(JSON.stringify(stored())).autoTranscribe, 'groq');
});

test('a first transcript carries the recording’s time, so one that arrives late from another device wins', async () => {
  const [automatic, asked] = [recording('20261028100000'), recording('20261029100000')];
  const { client } = harness({ selectedProvider: 'groq', keys: { groq: key }, autoTranscribe: 'groq', autoImports: true });
  await client.load();
  const at = (item: LocalRecording) => client.snapshot().entries[recordingKey(item)].updatedAt;
  await client.autoTranscribe([automatic], all);
  await client.start(asked);
  assert.equal(at(automatic), '2026-10-28T10:00:00.000Z');
  assert.equal(at(asked), '2026-10-29T10:00:01.000Z', 'one the person asked for beats an automatic one');
  // Corrected on another device before this one transcribed the recording, and only synced now.
  await client.mergeTranscript(automatic, { schema: 1, kind: 'lines', text: 'Hi, corrected.', updatedAt: '2026-10-28T10:05:00.000Z', source: 'groq', model: 'm', marks: [], speakers: [] });
  assert.equal(client.snapshot().entries[recordingKey(automatic)].text, 'Hi, corrected.');
  // Asked for again, the new one replaces what was there.
  await client.start(automatic, 'groq', 'again');
  assert.equal(client.snapshot().entries[recordingKey(automatic)].text, 'Hi.');
  assert.ok(Date.parse(at(automatic)) > Date.parse('2026-10-29T00:00:00.000Z'));
  // A recorder with a wrong clock doesn't make a transcript that nothing can replace.
  const future = recording('20991231235959');
  await client.start(future);
  assert.ok(Date.parse(at(future)) < Date.now() + 5000);
});

test('someone who agreed when recordings from iCloud were left out is not billed for them', async () => {
  const imported = recording('20261029100000', { transport: 'icloud' });
  const { client, sent, stored } = harness({ selectedProvider: 'groq', keys: { groq: key }, autoTranscribe: 'groq' });
  await client.load();
  await client.autoTranscribe([imported], all);
  assert.equal(sent.length, 0);
  assert.equal(client.snapshot().autoImports, false);
  await client.setAutoTranscribe(false);
  await client.setAutoTranscribe(true);
  assert.equal(parseTranscriptionCredentials(JSON.stringify(stored())).autoImports, true);
  await client.autoTranscribe([imported], all);
  assert.equal(sent.length, 1);
  await client.setAutoTranscribe(false);
  assert.equal('autoImports' in stored(), false);
});

test('a failed request pauses until resumed and is never retried; local pre-check failures only skip', async () => {
  const library = [recording('20261027100000'), recording('20261028100000'), recording('20261029100000', { uri: 'file:///missing.mp3' })];
  const { client, sent, failNext } = harness({ selectedProvider: 'groq', keys: { groq: key }, autoTranscribe: 'groq' });
  await client.load();
  await client.autoTranscribe(library, all);
  assert.equal(sent.length, 0);
  assert.equal(client.snapshot().autoPaused, false);
  failNext(true);
  await client.autoTranscribe(library, all);
  assert.deepEqual(sent.map(item => item.uri), [library[1].uri]);
  assert.equal(client.snapshot().autoPaused, true);
  failNext(false);
  await client.autoTranscribe(library, all);
  assert.equal(sent.length, 1);
  client.resumeAuto();
  await client.autoTranscribe(library, all);
  await client.autoTranscribe(library, all);
  assert.deepEqual(sent.map(item => item.uri), [library[1].uri, library[0].uri]);
  assert.equal(client.snapshot().autoPaused, false);
});

test('the question says how many are waiting, and when that isn’t certain yet', () => {
  assert.equal(waitingNow('recording', 0, 0), '0 recordings are waiting now.');
  assert.equal(waitingNow('recording', 1, 1), '1 recording is waiting now.');
  assert.equal(waitingNow('transcript', 3, 3), '3 transcripts are waiting now.');
  assert.equal(waitingNow('recording', 0, 12), 'Up to 12 recordings are waiting now.');
  assert.equal(waitingNow('transcript', 0, 1), 'Up to 1 transcript is waiting now.');
});
