import type { LocalRecording, Recording } from './types';

/** The recorder's listing plus recordings only saved on this iPhone, newest first. */
export function mergeRecordings(listing: Recording[], library: LocalRecording[]): Recording[] {
  const records = [...listing];
  for (const local of library) if (!records.some(item => item.id === local.id)) records.push(local);
  return records.sort((a, b) => wallClock(b.timestamp).localeCompare(wallClock(a.timestamp)) || b.id.localeCompare(a.id));
}

/** A recording can be saved by more than one transport; the most recent download wins. */
export function latestCopy(library: LocalRecording[], id: string): LocalRecording | undefined {
  return library.filter(item => item.id === id).sort((a, b) => b.downloadedAt.localeCompare(a.downloadedAt))[0];
}

/** `YYYYMMDDHHMMSS`, whichever naming the recorder used: some names are `PH` + `YYMMDDHHMMSS` (seen on firmware 1.8). */
export function wallClock(timestamp: string): string {
  return /^PH\d{12}$/.test(timestamp) ? `20${timestamp.slice(2)}` : timestamp;
}

/** When a recording started. Pocket names recordings by its clock, which apps set to UTC. */
export function recordedAt(recording: Pick<Recording, 'timestamp'>): Date | null {
  const parts = /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})$/.exec(wallClock(recording.timestamp))?.slice(1).map(Number);
  if (!parts) return null;
  const [year, month, day, hour, minute, second] = parts;
  const date = new Date(Date.UTC(year, month - 1, day, hour, minute, second));
  return Number.isFinite(date.getTime()) ? date : null;
}

/** The time of day a recording started, in this iPhone's time zone; names that hold no time are shown as they are. */
export function recordingTime(recording: Recording): string {
  return recordedAt(recording)?.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) ?? recording.timestamp;
}

const dayKey = (date: Date) => `${date.getFullYear()}-${date.getMonth()}-${date.getDate()}`;

/** `Today`, `Yesterday` or the date, in this iPhone's time zone. */
export function recordingDay(recording: Recording, now = new Date()): string {
  const date = recordedAt(recording);
  if (!date) return recording.date;
  if (dayKey(date) === dayKey(now)) return 'Today';
  if (dayKey(date) === dayKey(new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1))) return 'Yesterday';
  return date.toLocaleDateString([], { weekday: 'short', day: 'numeric', month: 'long',
    ...(date.getFullYear() === now.getFullYear() ? {} : { year: 'numeric' }) });
}

/** `16s`, `1m 8s` or `2h 5m`. */
export function formatDuration(seconds: number): string {
  if (seconds < 60) return `${seconds}s`;
  if (seconds < 3600) return `${Math.floor(seconds / 60)}m ${seconds % 60}s`;
  return `${Math.floor(seconds / 3600)}h ${Math.floor(seconds / 60) % 60}m`;
}
