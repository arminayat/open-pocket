import { randomUUID } from 'expo-crypto';
import * as SecureStore from 'expo-secure-store';
import { DEVICE_ID, deviceNoteText, parseDeviceNote, type DeviceNotes } from '@/lib/icloud/devices';
import { mergeDeletions, parseDeletions, type Deletions } from '@/lib/pocket/deletions';
import { publishSnapshot, readSnapshot } from './index-snapshots';
import { snapshotFolder } from './snapshot-folder';

const DEVICE_KEY = 'openpocket.device.v1';

/** Outlives a reinstall and stays on this iPhone, so a restored backup on a new one counts as another device. */
export async function loadDeviceId(): Promise<string> {
  const known = await SecureStore.getItemAsync(DEVICE_KEY);
  if (known && DEVICE_ID.test(known)) return known;
  const id = randomUUID().toLowerCase();
  await SecureStore.setItemAsync(DEVICE_KEY, id, { keychainAccessible: SecureStore.AFTER_FIRST_UNLOCK_THIS_DEVICE_ONLY });
  return id;
}

export function loadDeletions(): Promise<Deletions> {
  return readSnapshot(snapshotFolder('deletions'), value => mergeDeletions({}, parseDeletions(value)), {}, true);
}

export async function saveDeletions(value: Deletions): Promise<void> {
  publishSnapshot(snapshotFolder('deletions'), Object.values(value));
}

export function loadDevices(): Promise<DeviceNotes> {
  return readSnapshot(snapshotFolder('devices'), value => Object.fromEntries(Object.entries(value as Record<string, unknown>)
    .flatMap(([id, note]) => { const parsed = parseDeviceNote(JSON.stringify(note)); return parsed ? [[id, parsed]] : []; })), {});
}

export async function saveDevices(value: DeviceNotes): Promise<void> {
  publishSnapshot(snapshotFolder('devices'), Object.fromEntries(Object.entries(value).map(([id, note]) => [id, JSON.parse(deviceNoteText(note))])));
}
