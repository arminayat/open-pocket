import { useCallback, useEffect, useMemo, useState } from 'react';
import { Alert, AppState, Linking } from 'react-native';
import { useExport } from '@/contexts/export-context';
import { useTranscription } from '@/contexts/transcription-context';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import type { Todo } from '@/lib/ai/todos';
import type { LocalRecording } from '@/lib/pocket/types';
import { activeCorrections, applyCorrections } from '@/lib/transcription/corrections';
import { requireExportNative } from '../../../modules/pocket-export';

/** Asks for Reminders the first time; afterwards says where to turn it on. */
export async function allowReminders(): Promise<boolean> {
  const native = requireExportNative();
  const access = native.remindersAccess();
  if (access === 'granted') return true;
  if (access === 'undecided') return native.askReminders();
  Alert.alert('Open Pocket can’t use Reminders', 'Turn on Reminders for Open Pocket in the Settings app.', [
    { text: 'Cancel', style: 'cancel' },
    { text: 'Open Settings', isPreferred: true, onPress: () => void Linking.openSettings() },
  ]);
  return false;
}

/** Adds a recording's to-dos to Reminders and knows which are there, whoever added them. */
export function useReminders(recording: LocalRecording, title: string | undefined) {
  const { inReminders, addTodos } = useExport();
  const { corrections } = useTranscription();
  const [titles, setTitles] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const { id } = recording;
  const refresh = useCallback(() => inReminders(id).then(setTitles,
    cause => diagnostics.log('export', `Reading Reminders: ${safeErrorMessage(cause)}`)), [inReminders, id]);
  useEffect(() => {
    void refresh();
    // Reminders may have been deleted there meanwhile.
    const subscription = AppState.addEventListener('change', next => { if (next === 'active') void refresh(); });
    return () => subscription.remove();
  }, [refresh, title]);
  const add = async (todos: Todo[]) => {
    if (busy) return;
    setBusy(true);
    try { if (await allowReminders()) { await addTodos(recording, title, todos); await refresh(); } }
    catch (cause) { Alert.alert('Not added to Reminders', safeErrorMessage(cause)); }
    finally { setBusy(false); }
  };
  // A to-do whose name was corrected since is still the one in Reminders.
  const added = useMemo<ReadonlySet<string>>(() => {
    const words = activeCorrections(corrections);
    return new Set(titles.flatMap(item => [item, applyCorrections(item, words)]));
  }, [titles, corrections]);
  return { added, busy, add: (todos: Todo[]) => void add(todos) };
}
