export type Transport = 'bluetooth' | 'wifi';

export interface PocketDevice {
  id: string;
  name: string;
  rssi: number | null;
}

export interface DeviceInfo {
  battery: number | null;
  firmware: string;
  wifiFirmware: string;
}

export interface Recording {
  id: string;
  date: string;
  timestamp: string;
  durationSeconds: number;
}

export interface LocalRecording extends Recording {
  uri: string;
  bytes: number;
  transport: Transport | 'icloud';
  downloadedAt: string;
  /** The audio was deleted and its text kept: the checksum the audio had, which still identifies the recording. */
  textOnly?: string;
}

/** What the recorder is doing. `since` (milliseconds) is unknown when the recording had started before anyone was listening. */
export type RecordingNow = { since: number | null } | null;

export interface DownloadProgress {
  recordingId: string;
  transport: Transport;
  stage: string;
  receivedBytes: number;
  expectedBytes: number;
}

export interface DownloadTarget {
  uri: string;
  write(bytes: Uint8Array): void;
  commit(expectedBytes: number): Promise<LocalRecording>;
  abort(): void;
}

export type DiagnosticDetails = Record<string, string | number | boolean | null>;
export type DiagnosticLogger = (stage: string, message: string, details?: DiagnosticDetails) => void;

export interface PocketClient {
  scan(onDevice: (device: PocketDevice) => void): Promise<void>;
  stopScan(): void;
  /** `joined`: another part of the app is signed in on the open link, so this one only joins it. */
  connect(device: PocketDevice, key: string, joined?: boolean): Promise<DeviceInfo>;
  isConnected(): boolean;
  /** `mayStop` is asked in between: with many days it takes a while, and someone may want to record. */
  listRecordings(mayStop?: () => boolean): Promise<Recording[]>;
  /** Starts a recording, or leaves the one that is running alone. */
  startRecording(): Promise<void>;
  stopRecording(): Promise<void>;
  /** Called when a recording starts or stops, also by the button on the recorder. */
  onRecording(callback: (now: RecordingNow) => void): () => void;
  /** Deletes a recording from the recorder and checks that it is gone. */
  deleteRecording(recording: Recording): Promise<void>;
  download(recording: Recording, transport: Transport, target: DownloadTarget,
    onProgress: (progress: DownloadProgress) => void): Promise<LocalRecording>;
  cancel(): Promise<void>;
  disconnect(): Promise<void>;
  onDisconnect(callback: () => void): () => void;
}
