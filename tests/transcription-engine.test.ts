import assert from 'node:assert/strict';
import test from 'node:test';
import { transcribe } from '../src/lib/transcription/engine';
import { getTranscriptionProvider, isProviderId, TRANSCRIPTION_PROVIDERS, validateTranscriptionFile } from '../src/lib/transcription/providers';
import { assertTrustedTranscriptionUrl, MAX_RESPONSE_BYTES, parseTranscriptionJson, TranscriptionError, transcriptionJsonRequest } from '../src/lib/transcription/request';
import type { ProviderId, TranscribeOptions, TranscriptionTransport, TranscriptionUploadRequest } from '../src/lib/transcription/types';
import { spokenMp3 } from './pocket-mp3';

const options = (provider: ProviderId, overrides: Partial<TranscribeOptions> = {}): TranscribeOptions => ({
  provider, key: 'synthetic-private-key', uri: 'file:///recording.mp3', signal: new AbortController().signal,
  onJob: async () => {}, onStage: () => {}, ...overrides,
});
const unexpectedFetch: typeof fetch = async () => { throw new Error('Unexpected request'); };
/** Audio that isn't the Pocket's: sent whole. */
const read = async () => new Uint8Array([1, 2, 3]);
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status });
const transport = (body: unknown, status = 200): TranscriptionTransport => ({
  upload: async () => ({ status, body: JSON.stringify(body) }), fetch: unexpectedFetch, read,
});
const rejectsCode = (promise: Promise<unknown>, code: string) => assert.rejects(promise, error =>
  error instanceof TranscriptionError && error.code === code && !error.message.includes('synthetic-private-key'));

test('five providers have fixed models, key links and conservative direct upload limits', () => {
  assert.deepEqual(TRANSCRIPTION_PROVIDERS.map(provider => provider.id), ['openai', 'deepgram', 'assemblyai', 'elevenlabs', 'groq']);
  assert.equal(isProviderId('arbitrary'), false);
  assert.equal(isProviderId(null), false);
  assert.equal(isProviderId('groq'), true);
  for (const provider of TRANSCRIPTION_PROVIDERS) {
    assert.equal(new URL(provider.apiKeyUrl).protocol, 'https:');
    validateTranscriptionFile(provider.id, provider.maxBytes, provider.maxDurationSeconds);
    assert.throws(() => validateTranscriptionFile(provider.id, provider.maxBytes + 1), { code: 'file-too-large' });
  }
  assert.equal(getTranscriptionProvider('groq').maxBytes, 25_000_000);
  assert.throws(() => validateTranscriptionFile('assemblyai', 100, 36_001), { code: 'file-too-long' });
  assert.throws(() => validateTranscriptionFile('elevenlabs', 100, 36_001), { code: 'file-too-long' });
  assert.throws(() => validateTranscriptionFile('openai', 0), { code: 'unsupported-file' });
  assert.throws(() => validateTranscriptionFile('groq', NaN), { code: 'unsupported-file' });
});

test('OpenAI, Deepgram, ElevenLabs and Groq send their exact native upload contracts', async () => {
  const expected = {
    openai: { url: 'https://api.openai.com/v1/audio/transcriptions', parameters: { model: 'gpt-transcribe' } },
    deepgram: { url: 'https://api.deepgram.com/v1/listen?model=nova-3&smart_format=true&detect_language=true&mip_opt_out=true', parameters: undefined },
    elevenlabs: { url: 'https://api.elevenlabs.io/v1/speech-to-text', parameters: { model_id: 'scribe_v3', tag_audio_events: 'false', timestamps_granularity: 'word' } },
    groq: { url: 'https://api.groq.com/openai/v1/audio/transcriptions', parameters: { model: 'whisper-large-v3-turbo', response_format: 'verbose_json' } },
  };
  for (const provider of ['openai', 'deepgram', 'elevenlabs', 'groq'] as const) {
    let calls = 0;
    const result = await transcribe(options(provider), {
      fetch: unexpectedFetch, read,
      upload: async request => {
        calls++;
        assert.equal(request.url, expected[provider].url);
        assert.deepEqual(request.parameters, expected[provider].parameters);
        assert.equal(request.uri, 'file:///recording.mp3');
        assert.equal(request.mimeType, 'audio/mpeg');
        assert.ok(request.signal instanceof AbortSignal);
        assert.equal(request.headers.Accept, 'application/json');
        if (provider === 'elevenlabs') {
          assert.equal(request.headers['xi-api-key'], 'synthetic-private-key');
          assert.equal(request.headers.Authorization, undefined);
        } else assert.equal(request.headers.Authorization, `${provider === 'deepgram' ? 'Token' : 'Bearer'} synthetic-private-key`);
        // Multipart boundaries must be set by native transport, never a bare Content-Type header.
        assert.equal(request.headers['Content-Type'], provider === 'deepgram' ? 'audio/mpeg' : undefined);
        const body = provider === 'deepgram' ? { results: { channels: [{ alternatives: [{ transcript: 'Hello.' }] }] } } : { text: 'Hello.' };
        return { status: 200, body: JSON.stringify(body) };
      },
    });
    assert.deepEqual(result, { text: 'Hello.', model: getTranscriptionProvider(provider).model });
    assert.equal(calls, 1);
  }
});

test('AssemblyAI uploads then submits once, persists its id before polling and returns actual fallback model', async () => {
  const events: string[] = [];
  const result = await transcribe(options('assemblyai', { onJob: async id => { assert.equal(id, 'job-123'); events.push('persist'); } }), {
    read,
    upload: async request => {
      events.push('upload');
      assert.equal(request.url, 'https://api.assemblyai.com/v2/upload');
      assert.equal(request.headers.Authorization, 'synthetic-private-key');
      assert.equal(request.headers['Content-Type'], 'application/octet-stream');
      assert.equal(request.parameters, undefined);
      return { status: 200, body: JSON.stringify({ upload_url: 'https://cdn.assemblyai.com/upload/abc' }) };
    },
    fetch: async (input, init) => {
      assert.equal(new Headers(init?.headers).get('authorization'), 'synthetic-private-key');
      assert.equal(init?.redirect, 'error');
      if (init?.method === 'POST') {
        events.push('submit');
        assert.equal(input, 'https://api.assemblyai.com/v2/transcript');
        assert.deepEqual(JSON.parse(String(init.body)), {
          audio_url: 'https://cdn.assemblyai.com/upload/abc', speech_models: ['universal-3-5-pro', 'universal-2'], language_detection: true,
        });
        return json({ id: 'job-123', status: 'queued' });
      }
      events.push('poll');
      assert.equal(input, 'https://api.assemblyai.com/v2/transcript/job-123');
      return json({ id: 'job-123', status: 'completed', text: 'Hallo.', speech_model_used: 'universal-2' });
    },
  });
  assert.deepEqual(events, ['upload', 'submit', 'persist', 'poll']);
  assert.deepEqual(result, { text: 'Hallo.', model: 'universal-2' });
});

test('AssemblyAI resumes a saved job using GET only and accepts an empty no-speech transcript', async () => {
  let gets = 0;
  const result = await transcribe(options('assemblyai', {
    jobId: 'saved-job', onJob: async () => { assert.fail('Existing job must not be resubmitted'); },
  }), {
    read, upload: async () => { assert.fail('Existing job must not upload again'); },
    fetch: async (input, init) => {
      gets++;
      assert.equal(input, 'https://api.assemblyai.com/v2/transcript/saved-job');
      assert.equal(init?.method, 'GET');
      return json({ id: 'saved-job', status: 'completed', text: '', speech_model_used: 'universal-3-5-pro' });
    },
  });
  assert.equal(gets, 1);
  assert.equal(result.text, '');
  assert.equal(result.model, 'universal-3-5-pro');
});

test('AssemblyAI saves an accepted job when cancellation races with its submit response', async () => {
  const controller = new AbortController();
  const events: string[] = [];
  await rejectsCode(transcribe(options('assemblyai', {
    signal: controller.signal, onJob: async id => { events.push(`saved:${id}`); },
  }), {
    ...transport({ upload_url: 'https://cdn.assemblyai.com/upload/abc' }),
    fetch: async (_input, init) => {
      events.push(init?.method ?? 'unknown');
      controller.abort();
      assert.equal(init?.signal?.aborted, false, 'An in-flight job submission must finish its bounded receipt');
      return json({ id: 'accepted-job', status: 'queued' });
    },
  }), 'cancelled');
  assert.deepEqual(events, ['POST', 'saved:accepted-job']);
});

test('cancellation before AssemblyAI job submission sends no billable POST', async () => {
  const controller = new AbortController();
  await rejectsCode(transcribe(options('assemblyai', {
    signal: controller.signal,
    onStage: stage => { if (stage === 'Starting transcription') controller.abort(); },
  }), {
    ...transport({ upload_url: 'https://cdn.assemblyai.com/upload/abc' }), fetch: async () => { assert.fail('Cancelled before submit'); },
  }), 'cancelled');
});

test('persisting an AssemblyAI job is required before any polling', async () => {
  let fetches = 0;
  await rejectsCode(transcribe(options('assemblyai', {
    onJob: async () => { throw new Error('synthetic-private-key in unsafe storage error'); },
  }), {
    ...transport({ upload_url: 'https://cdn.assemblyai.com/upload/abc' }),
    fetch: async (_input, init) => {
      fetches++;
      assert.equal(init?.method, 'POST');
      return json({ id: 'saved-job' });
    },
  }), 'persist-job');
  assert.equal(fetches, 1);
});

test('AssemblyAI rejects untrusted upload URLs, job paths and unexpected job status or identity', async () => {
  for (const upload_url of ['https://attacker.test/upload/abc', 'http://cdn.assemblyai.com/upload/abc',
    'https://cdn.assemblyai.com.attacker.test/upload/abc', 'https://key@cdn.assemblyai.com/upload/abc', 'https://cdn.assemblyai.com/other']) {
    await rejectsCode(transcribe(options('assemblyai'), transport({ upload_url })), 'invalid-response');
  }
  for (const jobId of ['', '../private', 'id?key=secret', 'a'.repeat(161)]) {
    await rejectsCode(transcribe(options('assemblyai', { jobId }), {
      read, upload: async () => { assert.fail('Invalid saved id must not create a new job'); }, fetch: unexpectedFetch,
    }), 'invalid-response');
  }
  for (const result of [{ status: 'unknown' }, { status: 'completed', text: null }, { id: 'other', status: 'completed', text: 'Hi' }]) {
    await rejectsCode(transcribe(options('assemblyai', { jobId: 'job' }), {
      ...transport(null), fetch: async () => json(result),
    }), 'invalid-response');
  }
  await rejectsCode(transcribe(options('assemblyai', { jobId: 'job' }), {
    ...transport(null), fetch: async () => json({ status: 'error', error: 'synthetic-private-key' }),
  }), 'job-failed');
});

test('AssemblyAI retains usable text when optional model provenance is absent or changed', async () => {
  for (const [reported, expected] of [
    [undefined, 'unknown'], [null, 'unknown'], ['', 'unknown'], ['   ', 'unknown'],
    ['universal-3-5-pro', 'universal-3-5-pro'], ['universal-2', 'universal-2'], ['future-model', 'future-model'],
    ['a'.repeat(101), 'unknown'],
  ]) {
    const result = await transcribe(options('assemblyai', { jobId: 'job' }), {
      ...transport(null), fetch: async () => json({ status: 'completed', text: 'Keep this result.', speech_model_used: reported }),
    });
    assert.deepEqual(result, { text: 'Keep this result.', model: expected });
  }
});

test('missing and malformed text is rejected, with nested Deepgram validation', async () => {
  for (const body of [null, [], {}, { text: 42 }, { text: null }, { text: 'a'.repeat(2_000_001) }]) {
    await rejectsCode(transcribe(options('openai'), transport(body)), 'invalid-response');
  }
  for (const body of [{}, { results: {} }, { results: { channels: [] } },
    { results: { channels: [{ alternatives: [] }] } }, { results: { channels: [{ alternatives: [{ transcript: null }] }] } }]) {
    await rejectsCode(transcribe(options('deepgram'), transport(body)), 'invalid-response');
  }
  assert.equal((await transcribe(options('groq'), transport({ text: '' }))).text, '');
  assert.throws(() => parseTranscriptionJson('synthetic-private-key'), { code: 'invalid-response' });
  assert.throws(() => parseTranscriptionJson(JSON.stringify({ text: 'a'.repeat(MAX_RESPONSE_BYTES) })), { code: 'invalid-response' });
});

test('provider errors and uncertain POST failures never leak secrets or retry', async () => {
  for (const [status, code] of [[401, 'authentication'], [403, 'authentication'], [402, 'billing'], [429, 'rate-limit'],
    [413, 'file-too-large'], [415, 'unsupported-file'], [503, 'provider-unavailable'],
    [504, 'timeout'], [307, 'invalid-response']] as const) {
    let uploads = 0;
    await rejectsCode(transcribe(options('groq'), {
      fetch: unexpectedFetch, read, upload: async () => { uploads++; return { status, body: 'synthetic-private-key' }; },
    }), code);
    assert.equal(uploads, 1);
  }
  let posts = 0;
  await rejectsCode(transcribe(options('assemblyai'), {
    ...transport({ upload_url: 'https://cdn.assemblyai.com/upload/abc' }),
    fetch: async () => { posts++; throw new Error('synthetic-private-key'); },
  }), 'network');
  assert.equal(posts, 1);
  let uploads = 0;
  await rejectsCode(transcribe(options('elevenlabs'), {
    fetch: unexpectedFetch, read, upload: async () => { uploads++; throw new Error('synthetic-private-key'); },
  }), 'network');
  assert.equal(uploads, 1);
});

test('abort before upload or while waiting for an AssemblyAI poll makes no further request', async () => {
  const controller = new AbortController();
  controller.abort();
  await rejectsCode(transcribe(options('openai', { signal: controller.signal }), {
    fetch: unexpectedFetch, read, upload: async () => { assert.fail('Aborted upload must not start'); },
  }), 'cancelled');
  const pending = new AbortController();
  let polls = 0;
  const promise = transcribe(options('assemblyai', { signal: pending.signal, jobId: 'job' }), {
    ...transport(null), fetch: async () => {
      polls++;
      setTimeout(() => pending.abort(), 5);
      return json({ status: 'processing' });
    },
  });
  await rejectsCode(promise, 'cancelled');
  assert.equal(polls, 1);
});

test('HTTP helper rejects redirects, untrusted destinations and oversized responses', async () => {
  for (const url of ['http://api.assemblyai.com/v2/transcript/job', 'https://attacker.test/v2/transcript/job',
    'https://api.assemblyai.com/v2/transcript/job#fragment', 'https://secret@api.assemblyai.com/v2/transcript/job',
    'https://api.assemblyai.com/v2/private']) {
    assert.throws(() => assertTrustedTranscriptionUrl(url), { code: 'invalid-request' });
  }
  const url = 'https://api.assemblyai.com/v2/transcript/job';
  const signal = new AbortController().signal;
  await rejectsCode(transcriptionJsonRequest(url, { method: 'GET' }, signal, async () =>
    new Response('{}', { headers: { 'content-length': String(MAX_RESPONSE_BYTES + 1) } })), 'invalid-response');
  await rejectsCode(transcriptionJsonRequest(url, { method: 'GET' }, signal, async () => {
    const response = json({ text: 'Hi' });
    Object.defineProperty(response, 'redirected', { value: true });
    return response;
  }), 'invalid-response');
  let cancelled = false;
  await rejectsCode(transcriptionJsonRequest(url, { method: 'GET' }, signal, async () => new Response(new ReadableStream({
    start(controller) { controller.enqueue(new Uint8Array(MAX_RESPONSE_BYTES + 1)); },
    cancel() { cancelled = true; },
  }))), 'invalid-response');
  assert.equal(cancelled, true);
});

test('only an AssemblyAI job GET 404 is a terminal missing-job error', async () => {
  const signal = new AbortController().signal;
  const missing: typeof fetch = async () => json({ error: 'synthetic-private-key' }, 404);
  await rejectsCode(transcribe(options('assemblyai', { jobId: 'expired-job' }), {
    ...transport(null), fetch: missing,
  }), 'job-not-found');
  for (const [url, method] of [
    ['https://api.assemblyai.com/v2/transcript', 'POST'],
    ['https://api.assemblyai.com/v2/transcript/expired-job', 'POST'],
    ['https://api.openai.com/v1/audio/transcriptions', 'GET'],
  ]) {
    await rejectsCode(transcriptionJsonRequest(url, { method }, signal, missing), 'invalid-response');
  }
});

test('API keys are validated before calling a provider', async () => {
  for (const key of ['', 'has space', 'has\nnewline', '語', 'a'.repeat(4097)]) {
    await rejectsCode(transcribe(options('openai', { key }), {
      fetch: unexpectedFetch, read, upload: async (_request: TranscriptionUploadRequest) => { assert.fail('Invalid key'); },
    }), 'invalid-key');
  }
});

test('every provider with times gives lines with times, and speakers when asked and heard', async () => {
  const words = (key: string, speaker: string, unit = 1) => [
    ['Hello', 0.5, 0.9, 0], ['there.', 1, 1.4, 0], ['Hi,', 2, 2.2, 1], ['Anna.', 2.3, 2.9, 1],
  ].map(([text, start, end, who]) => ({ [key]: text, start: Number(start) * unit, end: Number(end) * unit, [speaker]: who }));
  const expected = { text: 'Hello there.\nHi, Anna.', marks: [500, 1400, 0, 2000, 2900, 1], speakers: ['', ''] };
  const text = 'Hello there. Hi, Anna.';

  const deepgram: string[] = [];
  assert.deepEqual(await transcribe(options('deepgram', { speakers: true }), { fetch: unexpectedFetch, read, upload: async request => {
    deepgram.push(request.url);
    return { status: 200, body: JSON.stringify({ results: { channels: [{ alternatives: [{ transcript: text, words: words('punctuated_word', 'speaker') }] }] } }) };
  } }), { ...expected, model: 'nova-3' });
  assert.match(deepgram[0], /&diarize_model=latest$/);

  const eleven: unknown[] = [];
  assert.deepEqual(await transcribe(options('elevenlabs', { speakers: true }), { fetch: unexpectedFetch, read, upload: async request => {
    eleven.push(request.parameters);
    const said = words('text', 'speaker_id').flatMap(word => [{ ...word, type: 'word', speaker_id: `speaker_${word.speaker_id}` },
      { type: 'spacing', text: ' ', start: word.end, end: word.end, speaker_id: `speaker_${word.speaker_id}` }]);
    return { status: 200, body: JSON.stringify({ text, words: [{ type: 'audio_event', text: '(laughs)', start: 0, end: 0.4 }, ...said] }) };
  } }), { ...expected, model: 'scribe_v3' });
  assert.deepEqual(eleven, [{ model_id: 'scribe_v3', tag_audio_events: 'false', timestamps_granularity: 'word', diarize: 'true' }]);

  let submitted: Record<string, unknown> = {};
  assert.deepEqual(await transcribe(options('assemblyai', { speakers: true }), {
    ...transport({ upload_url: 'https://cdn.assemblyai.com/upload/abc' }),
    fetch: async (_url, init) => {
      if (init?.method === 'POST') { submitted = JSON.parse(String(init.body)); return json({ id: 'job' }); }
      return json({ id: 'job', status: 'completed', text, speech_model_used: 'universal-2',
        words: words('text', 'speaker', 1000).map(word => ({ ...word, speaker: 'AB'[Number(word.speaker)] })) });
    },
  }), { ...expected, model: 'universal-2' });
  assert.equal(submitted.speaker_labels, true);

  // Whisper gives sentences with times but no speakers.
  assert.deepEqual(await transcribe(options('groq'), transport({ text: 'One. Two.',
    segments: [{ text: ' One.', start: 0, end: 1.5 }, { text: ' Two.', start: 4, end: 5 }] })),
  { text: 'One.\nTwo.', marks: [0, 1500, -1, 4000, 5000, -1], model: 'whisper-large-v3-turbo' });
});

test('one voice is not labelled, and an incomplete word list never shortens the text', async () => {
  const reply = (words: unknown[]) => transport({ text: 'Only one person talks here.', words });
  const single = await transcribe(options('elevenlabs', { speakers: true }), reply([
    { type: 'word', text: 'Only one person talks here.', start: 1, end: 3, speaker_id: 'speaker_0' }]));
  assert.deepEqual(single, { text: 'Only one person talks here.', marks: [1000, 3000, -1], model: 'scribe_v3' });
  const short = await transcribe(options('elevenlabs'), reply([{ type: 'word', text: 'Only', start: 1, end: 3 }]));
  assert.deepEqual(short, { text: 'Only one person talks here.', model: 'scribe_v3' });
});

test('a provider that refuses speakers or times is asked once more without them', async () => {
  for (const [provider, plain] of [['deepgram', undefined], ['elevenlabs', undefined], ['groq', 'json']] as const) {
    const requests: TranscriptionUploadRequest[] = [];
    const result = await transcribe(options(provider, { speakers: true }), { fetch: unexpectedFetch, read, upload: async request => {
      requests.push(request);
      if (requests.length === 1) return { status: 400, body: '{}' };
      return { status: 200, body: JSON.stringify(provider === 'deepgram'
        ? { results: { channels: [{ alternatives: [{ transcript: 'Hi.' }] }] } } : { text: 'Hi.' }) };
    } });
    assert.equal(result.text, 'Hi.');
    assert.equal(requests.length, 2);
    assert.equal(requests[1].parameters?.diarize, undefined);
    assert.equal(requests[1].url.includes('diarize'), false);
    assert.equal(requests[1].parameters?.response_format, plain);
  }
  let posts = 0;
  await transcribe(options('assemblyai', { speakers: true }), {
    ...transport({ upload_url: 'https://cdn.assemblyai.com/upload/abc' }),
    fetch: async (_url, init) => {
      if (init?.method !== 'POST') return json({ id: 'job', status: 'completed', text: 'Hi.' });
      posts++;
      return posts === 1 ? json({}, 400) : json({ id: 'job' });
    },
  });
  assert.equal(posts, 2);
});

test('OpenAI gets a long recording in pieces cut at pauses, and a second try only sends what is missing', async () => {
  const audio = spokenMp3([[true, 50], [false, 4], [true, 40]]);
  const sent: { offset: number; length: number }[] = [];
  const stages: string[] = [];
  let working = false;
  const pieces: TranscriptionTransport = { fetch: unexpectedFetch, read: async () => audio, upload: async request => {
    assert.deepEqual(request.parameters, { model: 'gpt-transcribe' });
    sent.push(request.range!);
    if (request.range!.offset) return working ? { status: 200, body: JSON.stringify({ text: 'And this is the second part.' }) } : { status: 401, body: '{}' };
    return { status: 200, body: JSON.stringify({ text: 'This is the first part.' }) };
  } };
  await rejectsCode(transcribe(options('openai'), pieces), 'authentication');
  assert.equal(sent.length, 2);
  assert.equal(sent[0].length + sent[1].length, audio.length);
  working = true;
  const result = await transcribe(options('openai', { onStage: stage => stages.push(stage) }), pieces);
  assert.equal(sent.length, 3);
  assert.equal(sent[2].offset, sent[1].offset);
  assert.equal(result.text, 'This is the first part.\nAnd this is the second part.');
  assert.equal(result.speakers, undefined);
  const [firstStart, , , secondStart] = result.marks!;
  assert.ok(firstStart < 200);
  assert.ok(Math.abs(secondStart - 54_000) < 300, String(secondStart));
  assert.deepEqual(stages.slice(-2), ['Transcribing, 50% done', 'Transcribing, 100% done']);
});
