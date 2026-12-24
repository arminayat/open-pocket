import { Alert } from 'react-native';
import { useAi } from '@/contexts/ai-context';
import { useExport } from '@/contexts/export-context';
import { useICloud } from '@/contexts/icloud-context';
import { useNotes } from '@/contexts/notes-context';
import { usePocket } from '@/contexts/pocket-context';
import { useTranscription } from '@/contexts/transcription-context';
import { summaryFor } from '@/lib/ai/auto';
import { latestCopy, recordingTime } from '@/lib/pocket/recording-list';
import type { Recording } from '@/lib/pocket/types';
import { recordingKey } from '@/lib/transcription/state';

const list = (parts: string[]) => parts.length > 1 ? `${parts.slice(0, -1).join(', ')} and ${parts[parts.length - 1]}` : parts[0];

/** Deletes recordings everywhere they are, after saying where that is. */
export function useDeleteRecordings() {
  const pocket = usePocket();
  const cloud = useICloud();
  const ai = useAi();
  const notes = useNotes();
  const transcription = useTranscription();
  const { folder } = useExport();

  /** Whether something to read would be lost with the recording. */
  const hasText = (recording: Recording) => {
    const local = latestCopy(pocket.library, recording.id);
    if (!local) return false;
    const key = recordingKey(local);
    return Boolean(transcription.entries[key]?.text?.trim() || ai.entries[key] || notes.entries[key]?.text.trim());
  };

  /** `onDeleted` runs when nothing is left of them; with the text kept, their page stays useful. */
  return (recordings: Recording[], onDeleted?: () => void) => {
    const [first] = recordings;
    if (!first) return;
    const single = recordings.length === 1;
    const onPhone = recordings.some(item => latestCopy(pocket.library, item.id));
    const places = [...(onPhone ? ['this iPhone'] : []), ...(cloud.enabled ? ['iCloud and your other devices'] : []), ...(pocket.device ? ['your Pocket'] : [])];
    const them = single ? 'it' : 'them';
    const message = [
      ...(places.length ? [`This deletes ${them} from ${list(places)}.`] : []),
      // The recorder deletes its copy once it's connected again.
      ...(pocket.saved && !pocket.device ? [`Your Pocket deletes ${them} the next time it connects.`] : []),
      ...(folder && recordings.some(hasText) ? [`Notes in “${folder.name}” stay.`] : []),
      'You can’t undo this.',
    ].join(' ');
    const remove = (keepText: boolean) => void pocket.deleteRecordings(recordings.map(item => item.id), keepText)
      .then(done => { if (done && !keepText) onDeleted?.(); });
    const local = latestCopy(pocket.library, first.id);
    const audioOnly = single && hasText(first) && !local?.textOnly;
    const title = single ? summaryFor(pocket.library, ai.entries, first.id)?.title ?? recordingTime(first) : '';
    Alert.alert(single ? `Delete “${title}”?` : `Delete ${recordings.length} recordings?`, message, [
      { text: audioOnly ? 'Delete everything' : 'Delete', style: 'destructive', onPress: () => remove(false) },
      ...(audioOnly ? [{ text: 'Delete audio, keep text', onPress: () => remove(true) }] : []),
      { text: 'Cancel', style: 'cancel' as const },
    ]);
  };
}
