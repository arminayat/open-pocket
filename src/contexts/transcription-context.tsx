import { createContext, useContext, useEffect, useState } from 'react';
import { AppState } from 'react-native';
import { useKeepAwake } from 'expo-keep-awake';
import { throwaway } from '@/lib/pocket/clutter';
import { createTranscriptionController } from '@/lib/transcription/controller';
import { transcribe } from '@/lib/transcription/engine';
import { discoverModels } from '@/lib/transcription/models';
import { transcriptionTransport } from '@/lib/transcription/transport';
import { diagnostics } from '@/lib/diagnostics';
import { usePocket } from './pocket-context';
import { useShortcuts } from './shortcuts';
import { checkTranscriptionRecording, loadCorrections, loadTranscriptionCredentials, loadTranscripts, saveCorrections, saveTranscriptionCredentials, saveTranscripts } from '@/storage/transcription';

function createController() {
  return createTranscriptionController({
    loadCredentials: loadTranscriptionCredentials, saveCredentials: saveTranscriptionCredentials,
    loadEntries: loadTranscripts, saveEntries: saveTranscripts, loadCorrections, saveCorrections,
    checkRecording: checkTranscriptionRecording,
    transcribe: options => transcribe(options, transcriptionTransport),
    listModels: (provider, key, signal) => discoverModels(provider, key, transcriptionTransport.fetch, signal),
    registerSecret: key => diagnostics.registerSecret(key),
  });
}
type Controller = ReturnType<typeof createController>;
type State = ReturnType<Controller['snapshot']> & Omit<Controller, 'subscribe' | 'snapshot' | 'load' | 'resumeAuto' | 'autoTranscribe'>;
const TranscriptionContext = createContext<State | null>(null);

function KeepTranscriptionAwake() { useKeepAwake('transcription'); return null; }

export function TranscriptionProvider({ children }: { children: React.ReactNode }) {
  const { busy, library, forgotten, dictations, lacksTranscript } = usePocket();
  const [client] = useState(createController);
  const [state, setState] = useState(() => client.snapshot());
  const [appActive, setAppActive] = useState(AppState.currentState === 'active');
  useEffect(() => {
    const unsubscribe = client.subscribe(() => setState(client.snapshot()));
    void client.load();
    const subscription = AppState.addEventListener('change', next => {
      setAppActive(next === 'active');
      if (next === 'background') client.cancel();
      // A failure paused automatic transcription; reopening the app tries the next recording.
      if (next === 'active') client.resumeAuto();
    });
    return () => { unsubscribe(); subscription.remove(); client.cancel(); };
  }, [client]);
  useEffect(() => {
    if (!state.loading && !state.saving && !state.active) void client.forget(forgotten);
  }, [client, forgotten, state.loading, state.saving, state.active]);
  useShortcuts({ ready: busy !== 'loading' && !state.loading && !state.saving && !state.active, appActive, library, dictations, forgotten,
    entries: state.entries, adoptText: client.adoptText });
  // Settle briefly after library or transcript changes (downloads, iCloud merges) before uploading anything.
  useEffect(() => {
    if (!state.autoTranscribe || state.autoPaused || state.active || state.loading) return;
    const timer = setTimeout(() => void client.autoTranscribe(library,
      { imports: lacksTranscript, skip: recording => throwaway(recording, dictations) }), 3000);
    return () => clearTimeout(timer);
  }, [client, library, dictations, lacksTranscript, state.autoTranscribe, state.autoPaused, state.active, state.loading, state.entries]);
  return <TranscriptionContext.Provider value={{ ...client, ...state }}>
    {state.active && <KeepTranscriptionAwake />}
    {children}
  </TranscriptionContext.Provider>;
}

export function useTranscription() {
  const context = useContext(TranscriptionContext);
  if (!context) throw new Error('TranscriptionProvider is missing.');
  return context;
}
