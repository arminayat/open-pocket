import { useCallback, useEffect, useMemo, useState } from 'react';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import { deviceThat } from '@/lib/icloud/devices';
import { createSharedController } from '@/lib/icloud/shared';
import type { Unwritten } from '@/lib/icloud/types';
import type { LocalRecording } from '@/lib/pocket/types';
import { recordingKey } from '@/lib/transcription/state';
import { loadDeletions, loadDeviceId, loadDevices, saveDeletions, saveDevices } from '@/storage/shared';

/** What was deleted, and what the person's other devices do. Everything that shows or fetches recordings goes by it. */
export function useSharedRecords() {
  const [client] = useState(() => createSharedController({ loadDeletions, saveDeletions, loadDevices, saveDevices }));
  const [state, setState] = useState(() => client.snapshot());
  const [deviceId, setDeviceId] = useState<string | null>(null);
  const [unwritten, setUnwritten] = useState<Unwritten>({ transcripts: [], summaries: [] });
  useEffect(() => {
    const unsubscribe = client.subscribe(() => setState(client.snapshot()));
    void client.load();
    // Without it this iPhone still reads what others say; it only can't tell them anything until the next start.
    loadDeviceId().then(setDeviceId, cause => diagnostics.log('icloud', `Device identity: ${safeErrorMessage(cause)}`));
    return unsubscribe;
  }, [client]);
  const { deletions, devices } = state;
  /** Recordings of which nothing is kept, not even text. */
  const forgotten = useMemo<ReadonlySet<string>>(() => new Set(Object.values(deletions).filter(item => !item.keepText).map(item => item.id)), [deletions]);
  const dictations = useMemo<ReadonlySet<string>>(() => new Set(Object.values(devices).flatMap(device => device.dictations)), [devices]);
  const transcriber = useMemo(() => deviceId ? deviceThat('transcribes', devices, deviceId) : undefined, [devices, deviceId]);
  const summarizer = useMemo(() => deviceId ? deviceThat('summarizes', devices, deviceId) : undefined, [devices, deviceId]);
  const mac = useMemo(() => deviceId ? deviceThat('usesPocket', devices, deviceId) : undefined, [devices, deviceId]);
  /**
   * Whether this iPhone may write a transcript for a recording that came through iCloud: no other device has one or makes one.
   * `perhaps`: also while that isn't certain, because the text may still arrive.
   */
  const lacksTranscript = useCallback((recording: LocalRecording, perhaps = false) =>
    !transcriber && (perhaps || unwritten.transcripts.includes(recordingKey(recording))), [transcriber, unwritten]);
  const lacksSummary = useCallback((recording: LocalRecording, perhaps = false) =>
    !summarizer && (perhaps || unwritten.summaries.includes(recordingKey(recording))), [summarizer, unwritten]);
  /** From iCloud sync, after each look at the library there. */
  const reportUnwritten = useCallback((found: Unwritten) =>
    setUnwritten(current => JSON.stringify(current) === JSON.stringify(found) ? current : found), []);
  return { deletions, forgotten, dictations, transcriber, mac, deviceId, lacksTranscript, lacksSummary, reportUnwritten,
    load: client.load, remove: client.remove, adoptDevices: client.adopt };
}
