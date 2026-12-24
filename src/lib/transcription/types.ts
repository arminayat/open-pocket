import type { TranscriptText } from './lines';

export type ProviderId = 'openai' | 'deepgram' | 'assemblyai' | 'elevenlabs' | 'groq';

/** Who wrote a transcript: a provider, Hex on the user's Mac, or any other app its text came from. */
export type TranscriptSource = ProviderId | 'hex' | 'other';

export interface TranscriptionProvider {
  id: ProviderId;
  name: string;
  /** Recommended speech model, used until the user chooses another. */
  model: string;
  maxBytes: number;
  maxDurationSeconds?: number;
  apiKeyUrl: string;
  pricingUrl: string;
  privacyUrl: string;
  description: string;
  /** What telling speakers apart costs on top; absent when the provider can't. */
  speakers?: { included: boolean; note: string };
}

export interface TranscriptionUploadRequest {
  url: string;
  headers: Record<string, string>;
  /** Present for multipart requests; absent for a raw binary body. */
  parameters?: Record<string, string>;
  mimeType: string;
  uri: string;
  /** Send only this part of the file. */
  range?: { offset: number; length: number };
  signal: AbortSignal;
}

export interface TranscriptionUploadResponse { status: number; body: string }

export interface TranscriptionTransport {
  upload: (request: TranscriptionUploadRequest) => Promise<TranscriptionUploadResponse>;
  /** The recording's bytes, to find its pauses. */
  read: (uri: string) => Promise<Uint8Array>;
  fetch: typeof fetch;
}

export interface TranscribeOptions {
  provider: ProviderId;
  key: string;
  /** Speech model; defaults to the provider's recommended model. */
  model?: string;
  uri: string;
  bytes?: number;
  /** Ask the provider to tell speakers apart, where it can. */
  speakers?: boolean;
  signal: AbortSignal;
  jobId?: string;
  onJob: (jobId: string) => Promise<void>;
  onStage: (stage: string) => void;
}

export interface TranscriptionResult extends TranscriptText { model: string }
