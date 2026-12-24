import type { Deletions } from '../pocket/deletions';
import type { LocalRecording } from '../pocket/types';
import type { DeviceNote, DeviceNotes } from './devices';
import type { AiProviderId } from '../ai/providers';
import type { SummaryEntry } from '../ai/state';
import type { NoteEntry } from '../notes/state';
import type { TranscriptEntry } from '../transcription/state';
import type { ProviderId, TranscriptSource } from '../transcription/types';

export interface RecordingManifest {
  schema: 1;
  id: string;
  date: string;
  timestamp: string;
  durationSeconds: number;
  bytes: number;
  sha256: string;
}

export interface TranscriptArtifact {
  schema: 1;
  kind: 'transcript';
  text: string;
  updatedAt: string;
  provider: ProviderId;
  model: string;
}

/** A transcript with a time and speaker for every line, or one written by another app. */
export interface LinesArtifact {
  schema: 1;
  kind: 'lines';
  text: string;
  updatedAt: string;
  source: TranscriptSource;
  model: string;
  /** Start, end (milliseconds) and speaker of each line of `text`; -1 where unknown. Empty when nothing is known. */
  marks: number[];
  speakers: string[];
}

export interface NoteArtifact {
  schema: 1;
  kind: 'note';
  text: string;
  updatedAt: string;
  revision: string;
}

/** An AI-written title and summary; `text` is the summary. */
export interface SummaryArtifact {
  schema: 1;
  kind: 'summary';
  title: string;
  text: string;
  updatedAt: string;
  provider: AiProviderId;
  model: string;
}

export type TextArtifact = TranscriptArtifact | LinesArtifact | NoteArtifact | SummaryArtifact;

export interface ICloudFile {
  path: string;
  downloaded: boolean;
  uploaded: boolean;
  conflict: boolean;
  /** When the file was written, in milliseconds; missing when iCloud doesn't know it. */
  modified?: number;
}

export interface ICloudTransport {
  identify(uri: string, expectedBytes: number): Promise<string>;
  scan(session: string): Promise<{ gathering: boolean; files: ICloudFile[]; errors: number }>;
  putAudio(session: string, folder: string, uri: string, bytes: number, sha: string): Promise<void>;
  putText(session: string, path: string, text: string): Promise<void>;
  readText(session: string, path: string): Promise<string | null>;
  downloadAudio(session: string, path: string, bytes: number, sha: string): Promise<string | null>;
  /**
   * Renames a recording folder, or merges it into `to` when that exists: missing files move across and
   * byte-identical duplicates are removed; anything else stays. `sha256` is the recording's audio checksum.
   */
  moveFolder(session: string, from: string, to: string, sha256: string): Promise<void>;
  /** Deletes a recording's own files, or only its audio. Anything else a person put in the folder stays. */
  removeRecording(session: string, folder: string, sha256: string, keepText: boolean): Promise<void>;
  /** Deletes one replaced transcript document. */
  removeText(session: string, path: string): Promise<void>;
  /**
   * The notes devices leave each other. One that is still in iCloud, or can't be read now, comes without its text. After a
   * reinstall there can be two versions of one; both come, and `writeDevice` replaces them.
   */
  readDevices(session: string): Promise<{ id: string; text?: string }[]>;
  writeDevice(session: string, id: string, text: string): Promise<void>;
}

export interface ICloudMaterial {
  recording: LocalRecording;
  transcript?: TranscriptEntry;
  note?: NoteEntry;
  summary?: SummaryEntry;
}

/** Recordings that came through iCloud and that no device has transcribed or summarized, by `recordingKey`. */
export interface Unwritten { transcripts: string[]; summaries: string[] }

export interface ICloudSyncOptions {
  session: string;
  materials: ICloudMaterial[];
  transport: ICloudTransport;
  sha256(text: string): Promise<string>;
  audioHashes: Map<string, string>;
  /** Documents already known to be older than what this device has. Their names are checksums, so that never changes. */
  settled?: Set<string>;
  /**
   * Takes over what every device deleted, corrected and dictated, this one before a reinstall included. Returns everything
   * deleted. `unread`: devices whose note is still on its way or can't be read now.
   */
  adoptDevices(notes: DeviceNotes, unread: string[]): Promise<Deletions>;
  /** What this device tells the others. */
  device?: { id: string; note(): DeviceNote };
  /** Without `uri` the recording's audio was deleted and only its text is left. */
  importRecording(manifest: RecordingManifest, uri: string | null): Promise<LocalRecording>;
  mergeTranscript(recording: LocalRecording, artifact: TranscriptArtifact | LinesArtifact): Promise<void>;
  mergeNote(recording: LocalRecording, artifact: NoteArtifact): Promise<void>;
  mergeSummary(recording: LocalRecording, artifact: SummaryArtifact): Promise<void>;
  /** What is still to be written, once a run could tell for every recording. */
  onUnwritten?(found: Unwritten): void;
  /** Throws after opt-out or an account/session change. Also checked after native calls. */
  checkActive(): void;
  onStage?(stage: string): void;
  /** Each counted failure, with what was being done, so the cause is not lost. */
  onError?(context: string, cause: unknown): void;
}

export interface ICloudSyncResult {
  pending: number;
  errors: number;
  conflicts: number;
  published: number;
  imported: number;
  uploaded: number;
}
