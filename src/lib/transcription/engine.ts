import { readFrames, speechFrames, splitAtPauses, spreadOverSpeech, type AudioPiece } from '../audio/mp3';
import { MAX_TRANSCRIPT, splitText, storeLines, type TranscriptLine } from './lines';
import { ASSEMBLY_AUTO, resolveModel, validModelId } from './models';
import { getTranscriptionProvider } from './providers';
import {
  assertTrustedTranscriptionUrl, checkTranscriptionStatus, parseTranscriptionJson,
  throwIfAborted, TranscriptionError, transcriptionJsonRequest,
} from './request';
import { transcriptFromReply } from './replies';
import type { ProviderId, TranscribeOptions, TranscriptionResult, TranscriptionTransport, TranscriptionUploadRequest } from './types';

const ASSEMBLY_BASE = 'https://api.assemblyai.com/v2';
const SESSION_TIMEOUT_MS = 20 * 60_000;
const OPENAI_FILE_LIMIT = 25_000_000;
/** Short enough that a line's time inside its piece is right to about a second, long enough to keep the context. */
const PIECE_SECONDS = 60;
const PIECES_AT_ONCE = 4;

function record(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw new TranscriptionError('invalid-response');
  return value as Record<string, unknown>;
}

/** The provider's text, with times and speakers when `reply` has them. */
function transcript(value: unknown, model: string, reply?: { provider: ProviderId; body: Record<string, unknown> }): TranscriptionResult {
  if (typeof value !== 'string' || value.length > MAX_TRANSCRIPT) throw new TranscriptionError('invalid-response');
  return { ...(reply ? transcriptFromReply(reply.provider, reply.body, value) : { text: value }), model };
}

/** A rejected request was never transcribed or billed, so it may be sent again without the optional parts. */
async function orWithoutExtras<T>(full: () => Promise<T>, plain: () => Promise<T>): Promise<T> {
  try { return await full(); }
  catch (error) {
    if (error instanceof TranscriptionError && error.code === 'invalid-request') return plain();
    throw error;
  }
}

function validJobId(value: unknown): string {
  if (typeof value !== 'string' || !/^[A-Za-z0-9_-]{1,160}$/.test(value)) {
    throw new TranscriptionError('invalid-response');
  }
  return value;
}

function wait(milliseconds: number, signal: AbortSignal): Promise<void> {
  throwIfAborted(signal);
  return new Promise((resolve, reject) => {
    const abort = () => { clearTimeout(timer); reject(new TranscriptionError('cancelled')); };
    const timer = setTimeout(() => { signal.removeEventListener('abort', abort); resolve(); }, milliseconds);
    signal.addEventListener('abort', abort, { once: true });
  });
}

async function upload(request: TranscriptionUploadRequest, transport: TranscriptionTransport): Promise<unknown> {
  assertTrustedTranscriptionUrl(request.url);
  throwIfAborted(request.signal);
  try {
    const response = await transport.upload(request);
    throwIfAborted(request.signal);
    checkTranscriptionStatus(response.status);
    return parseTranscriptionJson(response.body);
  } catch (error) {
    if (request.signal.aborted) throw new TranscriptionError('cancelled');
    if (error instanceof TranscriptionError) throw error;
    throw new TranscriptionError('network');
  }
}

async function transcribeAssembly(options: TranscribeOptions, transport: TranscriptionTransport): Promise<TranscriptionResult> {
  const { key, signal, onStage } = options;
  const headers = { Authorization: key, Accept: 'application/json' };
  let jobId = options.jobId;
  if (jobId !== undefined) validJobId(jobId);
  if (jobId === undefined) {
    onStage('Uploading audio');
    const uploaded = record(await upload({
      url: `${ASSEMBLY_BASE}/upload`, headers: { ...headers, 'Content-Type': 'application/octet-stream' },
      mimeType: 'audio/mpeg', uri: options.uri, signal,
    }, transport));
    let audioUrl: URL;
    try { audioUrl = new URL(String(uploaded.upload_url)); }
    catch { throw new TranscriptionError('invalid-response'); }
    if (audioUrl.origin !== 'https://cdn.assemblyai.com' || audioUrl.username || audioUrl.password
      || audioUrl.hash || !audioUrl.pathname.startsWith('/upload/')) throw new TranscriptionError('invalid-response');
    onStage('Starting transcription');
    const submit = (extras: Record<string, unknown>) => transcriptionJsonRequest(`${ASSEMBLY_BASE}/transcript`, {
      method: 'POST', headers: { ...headers, 'Content-Type': 'application/json' },
      body: JSON.stringify({ audio_url: audioUrl.href, language_detection: true, ...extras,
        speech_models: options.model && options.model !== ASSEMBLY_AUTO ? [options.model] : ['universal-3-5-pro', 'universal-2'] }),
    }, signal, transport.fetch, async body => {
      jobId = validJobId(record(body).id);
      // Persist the accepted ID before honoring cancellation or polling the billable job.
      try { await options.onJob(jobId); }
      catch { throw new TranscriptionError('persist-job'); }
    });
    if (options.speakers) await orWithoutExtras(() => submit({ speaker_labels: true }), () => submit({}));
    else await submit({});
  }
  validJobId(jobId);
  onStage('Transcribing audio');
  while (true) {
    const result = record(await transcriptionJsonRequest(`${ASSEMBLY_BASE}/transcript/${jobId}`, {
      method: 'GET', headers,
    }, signal, transport.fetch));
    if (result.id !== undefined && result.id !== jobId) throw new TranscriptionError('invalid-response');
    if (result.status === 'completed') {
      // This provenance field is optional; do not discard a paid result when it is absent.
      const reportedModel = result.speech_model_used;
      const model = typeof reportedModel === 'string' && reportedModel.trim() && reportedModel.length <= 100
        ? reportedModel : 'unknown';
      return transcript(result.text, model, { provider: 'assemblyai', body: result });
    }
    if (result.status === 'error') throw new TranscriptionError('job-failed');
    if (result.status !== 'queued' && result.status !== 'processing') throw new TranscriptionError('invalid-response');
    await wait(3_000, signal);
  }
}

/** Texts of pieces already transcribed, so trying again after a failure doesn't send or pay for them twice. */
const finishedPieces = new Map<string, Map<number, string>>();

/**
 * OpenAI returns text without times. Short pieces cut at pauses give every line a time, and let recordings larger
 * than OpenAI's 25 MB file limit through. Null when the file isn't in Pocket's audio format.
 */
async function transcribeInPieces(options: TranscribeOptions & { model: string }, transport: TranscriptionTransport,
  send: (range: { offset: number; length: number }) => Promise<unknown>): Promise<TranscriptionResult | null> {
  const { signal, onStage } = options;
  const frames = readFrames(await transport.read(options.uri));
  throwIfAborted(signal);
  if (!frames) return null;
  const speech = speechFrames(frames);
  const pieces = splitAtPauses(frames, speech, PIECE_SECONDS);
  const memory = `${options.uri}|${options.model}`;
  const texts = finishedPieces.get(memory) ?? new Map<number, string>();
  finishedPieces.set(memory, texts);

  async function one(piece: AudioPiece): Promise<void> {
    for (let attempt = 0; ; attempt++) {
      try {
        const { text } = record(await send({ offset: piece.offset, length: piece.length }));
        if (typeof text !== 'string') throw new TranscriptionError('invalid-response');
        texts.set(piece.offset, text);
        return;
      } catch (error) {
        const passing = error instanceof TranscriptionError && ['network', 'rate-limit', 'provider-unavailable'].includes(error.code);
        if (!passing || attempt >= 2) throw error;
        await wait(2_000 * 3 ** attempt, signal);
      }
    }
  }
  const waiting = pieces.filter(piece => !texts.has(piece.offset));
  const report = () => onStage(pieces.length > 1 ? `Transcribing, ${Math.round((texts.size / pieces.length) * 100)}% done` : 'Transcribing audio');
  report();
  let failure: unknown;
  await Promise.all(Array.from({ length: PIECES_AT_ONCE }, async () => {
    for (let piece = waiting.shift(); piece && !failure; piece = waiting.shift()) {
      try { await one(piece); report(); } catch (error) { failure ??= error; }
    }
  }));
  if (failure) throw failure;
  finishedPieces.delete(memory);
  const lines = pieces.flatMap((piece): TranscriptLine[] => {
    const parts = splitText(texts.get(piece.offset) ?? '', true);
    const times = spreadOverSpeech(parts.map(part => part.text), piece, frames, speech);
    return parts.map((part, index) => ({ ...part, ...times[index] }));
  });
  const stored = storeLines(lines);
  if (stored.text.length > MAX_TRANSCRIPT) throw new TranscriptionError('invalid-response');
  return { ...stored, model: options.model };
}

/** Sends audio only to the explicitly selected provider using the user's API key. */
export async function transcribe(options: TranscribeOptions, transport: TranscriptionTransport): Promise<TranscriptionResult> {
  throwIfAborted(options.signal);
  const provider = getTranscriptionProvider(options.provider);
  if (!options.key || options.key.length > 4096 || !/^[\x21-\x7e]+$/.test(options.key)) {
    throw new TranscriptionError('invalid-key');
  }
  if (options.jobId !== undefined && options.provider !== 'assemblyai') throw new TranscriptionError('invalid-request');
  if (options.model !== undefined && !validModelId(options.model)) throw new TranscriptionError('invalid-request');
  const model = resolveModel(provider.id, options.model);
  const controller = new AbortController();
  const onAbort = () => controller.abort();
  options.signal.addEventListener('abort', onAbort, { once: true });
  const timeout = setTimeout(() => controller.abort(), SESSION_TIMEOUT_MS);
  const current = { ...options, model, signal: controller.signal };
  try {
    if (provider.id === 'assemblyai') return await transcribeAssembly(current, transport);
    options.onStage('Uploading audio');
    const bearer = { Authorization: `Bearer ${options.key}`, Accept: 'application/json' };
    const send = (request: Pick<TranscriptionUploadRequest, 'url' | 'headers' | 'parameters' | 'range'>) =>
      upload({ uri: options.uri, signal: controller.signal, mimeType: 'audio/mpeg', ...request }, transport);
    if (provider.id === 'deepgram') {
      const listen = (extras: string) => send({
        url: `https://api.deepgram.com/v1/listen?model=${encodeURIComponent(model)}&smart_format=true&detect_language=true&mip_opt_out=true${extras}`,
        headers: { Authorization: `Token ${options.key}`, 'Content-Type': 'audio/mpeg', Accept: 'application/json' },
      });
      const body = record(options.speakers ? await orWithoutExtras(() => listen('&diarize_model=latest'), () => listen('')) : await listen(''));
      const channels = record(body.results).channels;
      if (!Array.isArray(channels) || !channels.length) throw new TranscriptionError('invalid-response');
      const alternatives = record(channels[0]).alternatives;
      if (!Array.isArray(alternatives) || !alternatives.length) throw new TranscriptionError('invalid-response');
      return transcript(record(alternatives[0]).transcript, model, { provider: 'deepgram', body });
    }
    if (provider.id === 'elevenlabs') {
      const convert = (extras: Record<string, string>) => send({ url: 'https://api.elevenlabs.io/v1/speech-to-text',
        headers: { 'xi-api-key': options.key, Accept: 'application/json' },
        parameters: { model_id: model, tag_audio_events: 'false', timestamps_granularity: 'word', ...extras } });
      const body = record(options.speakers ? await orWithoutExtras(() => convert({ diarize: 'true' }), () => convert({})) : await convert({}));
      return transcript(body.text, model, { provider: 'elevenlabs', body });
    }
    if (provider.id === 'groq') {
      const listen = (format: string) => send({ url: 'https://api.groq.com/openai/v1/audio/transcriptions', headers: bearer,
        parameters: { model, response_format: format } });
      const body = record(await orWithoutExtras(() => listen('verbose_json'), () => listen('json')));
      return transcript(body.text, model, { provider: 'groq', body });
    }
    // gpt-transcribe's documented minimal request returns JSON without response_format.
    const openAI = (range?: { offset: number; length: number }) => send({ url: 'https://api.openai.com/v1/audio/transcriptions',
      headers: bearer, parameters: { model }, ...(range ? { range } : {}) });
    const pieces = await transcribeInPieces(current, transport, openAI);
    if (pieces) return pieces;
    if ((options.bytes ?? 0) > OPENAI_FILE_LIMIT) throw new TranscriptionError('file-too-large');
    return transcript(record(await openAI()).text, model);
  } catch (error) {
    if (options.signal.aborted) throw new TranscriptionError('cancelled');
    if (controller.signal.aborted) throw new TranscriptionError('timeout');
    if (error instanceof TranscriptionError) throw error;
    throw new TranscriptionError('network');
  } finally {
    clearTimeout(timeout);
    options.signal.removeEventListener('abort', onAbort);
  }
}
