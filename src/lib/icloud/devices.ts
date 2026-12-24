import { mergeDeletions, parseDeletions, type Deletion } from '../pocket/deletions';
import { mergeCorrections, validCorrection, type StoredCorrection } from '../transcription/corrections';

/**
 * What one device tells the others: `devices/<device id>.json` in the iCloud container, next to the library and out of
 * sight. Only the device itself writes its file, so there are two versions of one only after a reinstall.
 */
export interface DeviceNote {
  name: string;
  /** This device transcribes or summarizes new recordings by itself, so the others leave them alone. */
  transcribes: boolean;
  summarizes: boolean;
  /** It brings new recordings from the recorder into the library by itself, so the others give them a moment to arrive. */
  fetches: boolean;
  /** A Mac that needs the recorder at any time, such as for dictation, so the others let go of it in between. */
  usesPocket: boolean;
  /** Recordings the Pocket made while its microphone was used for dictation. */
  dictations: string[];
  /** Everything this device knows was deleted or corrected, its own and what it learned from others. */
  deletions: Deletion[];
  corrections: StoredCorrection[];
  updatedAt: string;
}
export type DeviceNotes = Readonly<Record<string, DeviceNote>>;

export const DEVICE_ID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const MAX_IDS = 20_000;
/** A device that has been silent this long no longer counts as the one that does it. */
const ACTIVE_MS = 21 * 24 * 60 * 60 * 1000;
const REFRESH_MS = 3 * 24 * 60 * 60 * 1000;

export function parseCorrectionList(value: unknown): StoredCorrection[] {
  if (!Array.isArray(value)) return [];
  return value.flatMap(item => {
    const { wrong, right, updatedAt } = item && typeof item === 'object' ? item as Partial<StoredCorrection> : {};
    return typeof wrong === 'string' && (right === null || typeof right === 'string') && validCorrection(wrong, right ?? '')
      && typeof updatedAt === 'string' && Number.isFinite(Date.parse(updatedAt)) ? [{ wrong, right, updatedAt }] : [];
  });
}

/** A device's name on one line. Cleaning it again changes nothing, or its note would be written over and over. */
export const cleanDeviceName = (name: string) => name.replace(/[\x00-\x1f\x7f]/g, ' ').trim().slice(0, 80).trim();

/** Null for a file that can't be used. Unknown fields are ignored: a newer app may have written them. */
export function parseDeviceNote(text: string): DeviceNote | null {
  let value: Partial<DeviceNote> & { schema?: unknown };
  try { value = JSON.parse(text); } catch { return null; }
  if (!value || typeof value !== 'object' || value.schema !== 1 || typeof value.updatedAt !== 'string'
    || !Number.isFinite(Date.parse(value.updatedAt))) return null;
  return {
    name: typeof value.name === 'string' ? cleanDeviceName(value.name) : '',
    transcribes: value.transcribes === true, summarizes: value.summarizes === true,
    fetches: value.fetches === true, usesPocket: value.usesPocket === true,
    dictations: Array.isArray(value.dictations) ? value.dictations.filter(id => typeof id === 'string' && id.length <= 200).slice(-MAX_IDS) : [],
    deletions: parseDeletions(value.deletions), corrections: parseCorrectionList(value.corrections), updatedAt: value.updatedAt,
  };
}

export const deviceNoteText = (note: DeviceNote) => JSON.stringify({ schema: 1, ...note });

/** Two versions of one device's note: the newer one, with everything the older one knew. */
export function mergeDeviceNotes(a: DeviceNote, b: DeviceNote): DeviceNote {
  const [older, newer] = a.updatedAt <= b.updatedAt ? [a, b] : [b, a];
  return { ...newer, dictations: [...new Set([...older.dictations, ...newer.dictations])].slice(-MAX_IDS),
    deletions: Object.values(mergeDeletions(mergeDeletions({}, older.deletions), newer.deletions)),
    corrections: mergeCorrections(older.corrections, newer.corrections) };
}

/** Whether this device's file has to be written: something changed, or the last sign of life is getting old. */
export function noteChanged(next: DeviceNote, stored: DeviceNote | undefined, now = Date.now()): boolean {
  const content = ({ updatedAt: _updatedAt, ...rest }: DeviceNote) => JSON.stringify([rest.name, rest.transcribes, rest.summarizes, rest.fetches, rest.usesPocket, rest.dictations,
    [...rest.deletions].sort((a, b) => a.id.localeCompare(b.id)), [...rest.corrections].sort((a, b) => a.wrong.localeCompare(b.wrong))]);
  return !stored || content(next) !== content(stored)
    || ((next.transcribes || next.summarizes || next.fetches || next.usesPocket) && now - Date.parse(stored.updatedAt) > REFRESH_MS);
}

/** Another device than `own` that does something by itself, if one does. */
export function deviceThat(job: 'transcribes' | 'summarizes' | 'fetches' | 'usesPocket', devices: DeviceNotes, own: string, now = Date.now()): DeviceNote | undefined {
  return Object.entries(devices).filter(([id, device]) => id !== own && device[job] && now - Date.parse(device.updatedAt) < ACTIVE_MS)
    .map(([, device]) => device).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt))[0];
}
