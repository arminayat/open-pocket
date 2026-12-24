import * as SecureStore from 'expo-secure-store';
import { Directory, File, Paths } from 'expo-file-system';
import type { LocalRecording } from '@/lib/pocket/types';
import { parseCorrectionList } from '@/lib/icloud/devices';
import type { StoredCorrection } from '@/lib/transcription/corrections';
import { parseTranscriptionCredentials, parseTranscripts, type TranscriptionCredentials, type TranscriptEntry } from '@/lib/transcription/state';
import { publishSnapshot, readSnapshot } from './index-snapshots';
import { snapshotFolder } from './snapshot-folder';

const STORE_KEY = 'openpocket.transcription.v1';

export async function loadTranscriptionCredentials(): Promise<TranscriptionCredentials> {
  const text = await SecureStore.getItemAsync(STORE_KEY);
  return text ? parseTranscriptionCredentials(text) : { selectedProvider: 'openai', keys: {} };
}

export async function saveTranscriptionCredentials(value: TranscriptionCredentials): Promise<void> {
  await SecureStore.setItemAsync(STORE_KEY, JSON.stringify(value), {
    keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY,
  });
}

export function loadTranscripts(): Promise<Record<string, TranscriptEntry>> {
  return readSnapshot(snapshotFolder('transcripts'), parseTranscripts, {});
}

export async function saveTranscripts(entries: Record<string, TranscriptEntry>): Promise<void> {
  const values = Object.values(entries).map(({ unsaved: _unsaved, error: _error, ...entry }) => entry);
  publishSnapshot(snapshotFolder('transcripts'), values);
}

export function loadCorrections(): Promise<StoredCorrection[]> {
  return readSnapshot(snapshotFolder('corrections'), parseCorrectionList, []);
}

export async function saveCorrections(corrections: StoredCorrection[]): Promise<void> {
  publishSnapshot(snapshotFolder('corrections'), corrections);
}

export function checkTranscriptionRecording(recording: LocalRecording): void {
  const file = new File(recording.uri);
  const folder = new Directory(Paths.document, 'recordings');
  if (file.parentDirectory.uri !== folder.uri || !/^[\w-]+\.mp3$/.test(file.name)
    || !file.exists || file.size !== recording.bytes) {
    throw new Error('The downloaded audio is missing or has changed.');
  }
}
