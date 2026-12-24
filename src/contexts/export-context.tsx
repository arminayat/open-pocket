import { createContext, useContext, useEffect, useEffectEvent, useState } from 'react';
import { AppState } from 'react-native';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import { createExportController } from '@/lib/export/controller';
import { noteCandidates } from '@/lib/export/notes';
import { isClutter } from '@/lib/pocket/clutter';
import { recordedAt } from '@/lib/pocket/recording-list';
import { loadExport, saveExport } from '@/storage/export';
import { requireExportNative } from '../../modules/pocket-export';
import { useAi } from './ai-context';
import { useNotes } from './notes-context';
import { usePocket } from './pocket-context';
import { useTranscription } from './transcription-context';

/** Changes settle this long before notes are written, so an edit in progress isn't written word by word. */
const SETTLE_MS = 4000;
const RETRY_MS = 60_000;

function createController() {
  return createExportController({
    load: loadExport, save: saveExport, native: requireExportNative,
    describe: (recording, title) => {
      const day = recordedAt(recording)?.toLocaleDateString([], { dateStyle: 'long' }) ?? recording.date;
      return title ? `From “${title}”, ${day}` : `From a recording, ${day}`;
    },
    onError: (context, cause) => diagnostics.log('export', `${context}: ${safeErrorMessage(cause)}`),
  });
}
type Controller = ReturnType<typeof createController>;
type State = ReturnType<Controller['snapshot']> & Omit<Controller, 'subscribe' | 'snapshot' | 'load' | 'run' | 'addAutomatically'>;
const ExportContext = createContext<State | null>(null);

export function ExportProvider({ children }: { children: React.ReactNode }) {
  const { library, dictations, busy } = usePocket();
  const transcription = useTranscription();
  const ai = useAi();
  const notes = useNotes();
  const [client] = useState(createController);
  const [state, setState] = useState(() => client.snapshot());
  useEffect(() => {
    const unsubscribe = client.subscribe(() => setState(client.snapshot()));
    void client.load();
    return unsubscribe;
  }, [client]);

  const run = useEffectEvent(() => void client.run(noteCandidates(
    { library, transcripts: transcription.entries, summaries: ai.entries, notes: notes.entries }, {
      skip: (recording, transcript) => isClutter(recording, dictations, { transcript, written: false }),
      waits: entry => ai.awaitsSummary(entry.recordingKey),
    })));
  const ready = Boolean(state.folder) && busy !== 'loading' && !transcription.loading && !ai.loading && !notes.loading;
  const first = !state.count;
  useEffect(() => {
    if (!ready) return;
    // Someone who just chose the folder is looking at it.
    const timer = setTimeout(run, first ? 300 : SETTLE_MS);
    return () => clearTimeout(timer);
  }, [ready, first, state.chosen, state.audio, library, transcription.entries, ai.entries, ai.autoSummarize, ai.autoPaused, notes.entries]);
  useEffect(() => {
    if (!ready) return;
    const subscription = AppState.addEventListener('change', next => { if (next === 'active') run(); });
    const timer = state.waiting ? setInterval(run, RETRY_MS) : undefined;
    return () => { subscription.remove(); clearInterval(timer); };
  }, [ready, state.waiting]);

  const { written } = ai;
  useEffect(() => {
    if (written) void client.addAutomatically(written.recording, written.summary)
      .catch(cause => diagnostics.log('export', `Adding to-dos to Reminders: ${safeErrorMessage(cause)}`));
  }, [client, written]);
  return <ExportContext.Provider value={{ ...client, ...state }}>{children}</ExportContext.Provider>;
}

export function useExport() {
  const context = useContext(ExportContext);
  if (!context) throw new Error('ExportProvider is missing.');
  return context;
}
