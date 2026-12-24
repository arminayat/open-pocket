import { Directory, File, Paths, type FileHandle } from 'expo-file-system';
import type { DownloadTarget, LocalRecording, Recording, Transport } from '@/lib/pocket/types';
import { parseManifest } from '@/lib/icloud/archive';
import type { RecordingManifest } from '@/lib/icloud/types';
import type { Deletions } from '@/lib/pocket/deletions';
import { createIndexPublicationQueue, indexRecording, type StoredRecording } from './library-index';
import { publishIndexSnapshot, readIndexSnapshot } from './index-snapshots';
import { snapshotFolder } from './snapshot-folder';

const directory = () => new Directory(Paths.document, 'recordings');
const publishLibrary = createIndexPublicationQueue();
const indexStorage = () => snapshotFolder('recordings');

/** The recordings whose files are here. Only leaf names are stored: iOS can change the container's path. */
function present(folder: Directory, entries: StoredRecording[]): LocalRecording[] {
  return entries.flatMap(({ filename, ...metadata }) => {
    const file = new File(folder, filename);
    return metadata.textOnly || (file.exists && file.size === metadata.bytes) ? [{ ...metadata, uri: file.uri }] : [];
  });
}

export async function loadLibrary(): Promise<LocalRecording[]> {
  const folder = directory();
  folder.create({ idempotent: true, intermediates: true });
  for (const entry of folder.list()) {
    if (entry instanceof File && entry.name.endsWith('.part')) entry.delete();
  }
  try {
    const entries = await readIndexSnapshot(indexStorage());
    for (const { filename, textOnly } of entries) {
      // The app was closed right before the audio could go.
      const file = new File(folder, filename);
      if (textOnly && file.exists) file.delete();
    }
    return present(folder, entries);
  } catch { return []; }
}

export function createDownloadTarget(recording: Recording, transport: Transport): DownloadTarget {
  if (!/^[\w-]{1,80}$/.test(recording.date) || !/^[\w-]{1,80}$/.test(recording.timestamp)) {
    throw new Error('The recorder returned an invalid recording filename.');
  }
  const folder = directory();
  folder.create({ idempotent: true, intermediates: true });
  const stem = `${recording.date}_${recording.timestamp}_${transport}_${Date.now()}`;
  const part = new File(folder, `${stem}.part`);
  part.create();
  let handle: FileHandle | null = null;
  let phase: 'writing' | 'committing' | 'complete' | 'aborted' = 'writing';
  const close = () => { try { handle?.close(); } finally { handle = null; } };
  return {
    uri: part.uri,
    write(bytes) {
      if (phase !== 'writing') throw new Error('The download has already ended.');
      handle ??= part.open();
      handle.writeBytes(bytes);
    },
    async commit(expectedBytes) {
      if (phase !== 'writing') throw new Error('The download has already ended.');
      phase = 'committing';
      close();
      if (!Number.isSafeInteger(expectedBytes) || expectedBytes <= 0 || part.size !== expectedBytes) {
        throw new Error('The downloaded recording is incomplete. Try downloading it again.');
      }
      // Read the index without startup cleanup: another .part is never removed during a transfer.
      return publishLibrary(async () => {
        const storage = indexStorage();
        const previous = await readIndexSnapshot(storage);
        // No await after this check: publication is the terminal completion boundary.
        if ((phase as string) === 'aborted') throw new Error('Download cancelled.');
        const file = new File(folder, `${stem}.mp3`);
        part.moveSync(file);
        const local: LocalRecording = { ...recording, uri: file.uri, bytes: expectedBytes, transport, downloadedAt: new Date().toISOString() };
        const replaced = previous.filter(item => item.id === recording.id && item.transport === transport);
        const next = [indexRecording(local, file.name), ...previous.filter(item => item.id !== recording.id || item.transport !== transport)];
        try { publishIndexSnapshot(storage, next); }
        catch (error) { file.delete(); throw error; }
        phase = 'complete';
        for (const old of replaced) {
          try { const oldFile = new File(folder, old.filename); if (oldFile.exists) oldFile.delete(); } catch { /* orphan is harmless */ }
        }
        return local;
      });
    },
    abort() {
      if (phase === 'complete' || phase === 'aborted') return;
      phase = 'aborted';
      close();
      if (part.exists) part.delete();
    },
  };
}

/** A recording that arrived while the app wasn't open. Copied, so nothing is lost when the app ends before it is in the index. */
export function adoptArrival({ uri, bytes, ...recording }: Recording & { uri: string; bytes: number }): Promise<LocalRecording> {
  return publishLibrary(async () => {
    const folder = directory();
    folder.create({ idempotent: true, intermediates: true });
    const storage = indexStorage();
    const previous = await readIndexSnapshot(storage);
    const known = present(folder, previous).find(item => item.id === recording.id && !item.textOnly);
    if (known) return known;
    const file = new File(folder, `${recording.date}_${recording.timestamp}_bluetooth_${Date.now()}.mp3`);
    new File(uri).copySync(file);
    if (file.size !== bytes) { file.delete(); throw new Error('A recording that arrived in the background is incomplete.'); }
    const local: LocalRecording = { ...recording, uri: file.uri, bytes, transport: 'bluetooth', downloadedAt: new Date().toISOString() };
    try { publishIndexSnapshot(storage, [indexRecording(local, file.name), ...previous]); }
    catch (error) { file.delete(); throw error; }
    return local;
  });
}

/**
 * Deletes recordings from this iPhone, or only their audio when the text stays, and returns what is left. `checksum`
 * identifies audio that is about to go; without one the audio stays for now. Safe to repeat: whatever an interruption
 * left over is finished the next time.
 */
export function deleteFromLibrary(ids: ReadonlySet<string>, deletions: Deletions,
  checksum: (item: { id: string; uri: string; bytes: number }) => Promise<string | null>): Promise<LocalRecording[]> {
  return publishLibrary(async () => {
    const folder = directory();
    const storage = indexStorage();
    const next: StoredRecording[] = [];
    const whole: File[] = [];
    const audioOnly: File[] = [];
    for (const item of await readIndexSnapshot(storage)) {
      const deletion = ids.has(item.id) ? deletions[item.id] : undefined;
      const file = new File(folder, item.filename);
      if (deletion && !deletion.keepText) { whole.push(file); continue; }
      if (!deletion || item.textOnly || !file.exists) { next.push(item); continue; }
      const textOnly = await checksum({ id: item.id, uri: file.uri, bytes: item.bytes });
      next.push(textOnly ? { ...item, textOnly } : item);
      if (textOnly) audioOnly.push(file);
    }
    // An index entry without its file is dropped at the next start, and leftover audio of a kept text is deleted then.
    for (const file of whole) if (file.exists) file.delete();
    publishIndexSnapshot(storage, next);
    for (const file of audioOnly) if (file.exists) file.delete();
    return present(folder, next);
  });
}

/** The native importer verifies SHA-256 before returning this fixed local audio path. Without audio only text is left. */
export function adoptCloudRecording(value: RecordingManifest, uri: string | null): Promise<LocalRecording> {
  return publishLibrary(async () => {
    const manifest = parseManifest(JSON.stringify(value));
    const folder = directory();
    folder.create({ idempotent: true, intermediates: true });
    const file = new File(folder, `icloud_${manifest.sha256}.mp3`);
    if (uri !== null && (uri !== file.uri || !file.exists || file.size !== manifest.bytes)) {
      throw new Error('The downloaded iCloud audio is missing or has changed. Try syncing again.');
    }
    const storage = indexStorage();
    const previous = await readIndexSnapshot(storage);
    const existing = previous.find(item => item.filename === file.name && item.id === manifest.id);
    if (existing) {
      if (existing.bytes !== manifest.bytes || existing.date !== manifest.date || existing.timestamp !== manifest.timestamp
        || existing.durationSeconds !== manifest.durationSeconds) throw new Error('The saved recording conflicts with its iCloud metadata.');
      const { filename: _filename, ...metadata } = existing;
      return { ...metadata, uri: file.uri };
    }
    const local: LocalRecording = {
      id: manifest.id, date: manifest.date, timestamp: manifest.timestamp, durationSeconds: manifest.durationSeconds,
      uri: file.uri, bytes: manifest.bytes, transport: 'icloud', downloadedAt: new Date().toISOString(),
      ...(uri === null ? { textOnly: manifest.sha256 } : {}),
    };
    // Keep the verified file on a failed publication so the next sync can adopt it without another download.
    publishIndexSnapshot(storage, [indexRecording(local, file.name), ...previous]);
    return local;
  });
}
