import { requireOptionalNativeModule } from 'expo';
import { Platform } from 'react-native';

/** What the service does with the recorder while Open Pocket isn't open. */
export interface RecorderSetup {
  /** The recorder's CoreBluetooth identifier. */
  peripheral: string;
  /** Stays connected and fetches new recordings. */
  receives: boolean;
  /** A Mac uses the same Pocket, so this iPhone lets go of it after every look. */
  shares: boolean;
  /** Asks "Still recording?" after this many hours; 0 never does. */
  reminderHours: number;
  /** Recordings that are here already or aren't wanted. */
  skip: string[];
  /** Deleted in the app, so they go on the recorder too. */
  deletions: string[];
}
export interface ArrivedRecording { id: string; date: string; timestamp: string; durationSeconds: number; bytes: number; uri: string }
/** `since` in milliseconds; missing when the recording had started before anyone was listening. */
export interface RecordingNow { recording: boolean; since?: number }
export type RecorderCommand = 'start' | 'stop';
export type AlertAccess = 'granted' | 'denied' | 'undecided';

type Events = {
  /** The recording the service still fetches while the app waits for the recorder; empty when it is done. */
  onReceiving(progress: { id?: string; received?: number; expected?: number }): void;
  /** A control or Shortcuts, while the app holds the recorder. Answered with `answer` within ten seconds. */
  onCommand(event: { id: number; command: RecorderCommand }): void;
  /** The service ended its connection; the app's own one would keep the recorder connected. */
  onDisconnect(): void;
  /** A shortcut saved a transcript. */
  onText(): void;
};

export interface NativeRecorder {
  addListener<Name extends keyof Events>(event: Name, listener: Events[Name]): { remove(): void };
  configure(setup: RecorderSetup | null, key: string | null): Promise<void>;
  /** The service takes the recorder: the app went to the background. */
  resume(): Promise<void>;
  /** The app wants it back. Waits for a recording that is being fetched. True when there is a link the app can join. */
  pause(): Promise<boolean>;
  /** The service ends its own connection. */
  letGo(): Promise<void>;
  cancelDownload(): Promise<void>;
  arrivals(): Promise<ArrivedRecording[]>;
  adopted(id: string): Promise<void>;
  noteRecording(recording: boolean, since: number | null, inReach: boolean): Promise<void>;
  recording(): Promise<RecordingNow>;
  /** Whether the app is still to carry out this command: whoever asked may have given up, or the service took it back. */
  isAsked(id: number): Promise<boolean>;
  answer(id: number, problem: string | null): Promise<void>;
  /**
   * The recordings "Get Recording" can choose from; `file` is a name in the app's `recordings` folder, and `transcript`
   * says which transcript the recording has. A text comes back with the `transcript` its recording had back then.
   */
  shelve(list: { id: string; file: string; transcript: string | null }[]): Promise<void>;
  texts(): Promise<{ name: string; id: string; text: string; transcript: string | null; savedAt: number }[]>;
  textAdopted(name: string): Promise<void>;
  alertAccess(): Promise<AlertAccess>;
  askForAlerts(): Promise<boolean>;
}

/** Null on Android and in builds made before it; the app then only works with the recorder while it is open. */
export const recorderService = Platform.OS === 'ios' ? requireOptionalNativeModule<NativeRecorder>('PocketRecorder') : null;
