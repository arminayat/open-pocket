import type { DownloadProgress, RecordingNow } from './types';

export interface RecorderStatus {
  tone: 'recording' | 'ready' | 'working' | 'away';
  title: string;
  /** Null while a recording's time is shown instead. */
  detail: string | null;
  /** What the button does; there is none while pressing it could only mean waiting. */
  action: 'start' | 'stop' | 'connect' | null;
}

/** What the bar above the recordings says about the recorder, and the one thing to do about it. */
export function recorderStatus({ busy, connected, isDisconnected, recording, progress, battery, autoDownload }: {
  busy: string | null; connected: boolean;
  /** Someone tapped Disconnect. */
  isDisconnected: boolean;
  recording: RecordingNow; progress: DownloadProgress | null; battery: number | null; autoDownload: boolean;
}): RecorderStatus {
  if (busy === 'starting' || busy === 'stopping') {
    return { tone: 'working', title: !connected ? 'Connecting to your Pocket…' : busy === 'starting' ? 'Starting…' : 'Stopping…', detail: '', action: null };
  }
  if (recording) return { tone: 'recording', title: 'Recording', detail: recording.since === null ? 'Started on your Pocket' : null, action: 'stop' };
  if (progress) {
    const percent = progress.expectedBytes ? Math.min(99, Math.floor(progress.receivedBytes / progress.expectedBytes * 100)) : 0;
    return { tone: 'working', title: 'Saving a recording', detail: percent ? `${percent}%` : 'Just a moment', action: 'start' };
  }
  if (connected) {
    const detail = battery === null ? 'New recordings arrive by themselves' : battery <= 15 ? `Low battery: ${battery}%` : `Connected · ${battery}%`;
    return { tone: 'ready', title: 'Pocket is ready', detail, action: 'start' };
  }
  if (busy) return { tone: 'working', title: 'Looking for your Pocket…', detail: 'Keep it near your iPhone', action: null };
  return { tone: 'away', title: 'Pocket isn’t connected', action: 'connect',
    detail: !autoDownload ? '“Get new recordings” is off' : isDisconnected ? 'Tap Connect to get new recordings' : 'New recordings arrive when it’s near' };
}

/** `0:07`, `12:31` or `1:02:05`. */
export function clock(milliseconds: number): string {
  const seconds = Math.max(0, Math.floor(milliseconds / 1000));
  const two = (value: number) => String(value).padStart(2, '0');
  const [hours, minutes] = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60];
  return hours ? `${hours}:${two(minutes)}:${two(seconds % 60)}` : `${minutes}:${two(seconds % 60)}`;
}
