import { createContext, useContext, useEffect, useMemo, useState } from 'react';
import { AppState } from 'react-native';
import { fetch as expoFetch } from 'expo/fetch';
import { unsummarized } from '@/lib/ai/auto';
import { createAiController } from '@/lib/ai/controller';
import { discoverAiModels, summarizeTranscript } from '@/lib/ai/generate';
import { authorizeOpenRouter } from '@/lib/ai/openrouter-auth';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import { AiError } from '@/lib/ai/request';
import { recordingKey } from '@/lib/transcription/state';
import { loadAiSettings, loadStyles, loadSummaries, saveAiSettings, saveStyles, saveSummaries } from '@/storage/ai';
import { useChatGPT } from './chatgpt-context';
import { usePocket } from './pocket-context';
import { useTranscription } from './transcription-context';

const fetcher = expoFetch as typeof fetch;

function createController(planToken: () => Promise<string | null>) {
  return createAiController({
    loadSettings: loadAiSettings, saveSettings: saveAiSettings,
    loadEntries: loadSummaries, saveEntries: saveSummaries,
    planToken, authorizeOpenRouter,
    loadStyles, saveStyles,
    summarize: (credential, model, transcript, request, signal) => summarizeTranscript(credential, model, transcript, request, fetcher, signal),
    listModels: (credential, signal) => discoverAiModels(credential, fetcher, signal),
    registerSecret: secret => diagnostics.registerSecret(secret),
    onError: (context, cause) => diagnostics.log('ai', `${context}: ${cause instanceof AiError && cause.detail
      ? `${cause.message} (${cause.detail})` : safeErrorMessage(cause)}`),
  });
}
type Controller = ReturnType<typeof createController>;
type State = ReturnType<Controller['snapshot']> & Omit<Controller, 'subscribe' | 'snapshot' | 'load' | 'resumeAuto' | 'autoSummarize' | 'awaits'> & {
  /** Whether a recording's summary is still going to be written without anyone asking. */
  awaitsSummary(key: string): boolean;
};
const AiContext = createContext<State | null>(null);

export function AiProvider({ children }: { children: React.ReactNode }) {
  const { planToken } = useChatGPT();
  const { library, forgotten, lacksSummary } = usePocket();
  const transcription = useTranscription();
  const [client] = useState(() => createController(planToken));
  const [state, setState] = useState(() => client.snapshot());
  useEffect(() => {
    const unsubscribe = client.subscribe(() => setState(client.snapshot()));
    void client.load();
    const subscription = AppState.addEventListener('change', next => {
      if (next === 'background') client.cancel();
      // A failure paused automatic summaries; reopening the app tries the next recording.
      if (next === 'active') client.resumeAuto();
    });
    return () => { unsubscribe(); subscription.remove(); client.cancel(); };
  }, [client]);
  useEffect(() => { if (!state.loading && !state.saving) void client.forget(forgotten); }, [client, forgotten, state.loading, state.saving]);
  const candidates = useMemo(() => state.autoSummarize
    ? unsummarized(library, transcription.entries, state.entries, state.autoImports ? lacksSummary : () => false) : [],
    [state.autoSummarize, state.autoImports, library, transcription.entries, state.entries, lacksSummary]);
  // Settle briefly after transcripts change before sending anything.
  useEffect(() => {
    if (!candidates.length || state.autoPaused || state.active || state.loading) return;
    const timer = setTimeout(() => void client.autoSummarize(candidates), 3000);
    return () => clearTimeout(timer);
  }, [client, candidates, state.autoPaused, state.active, state.loading]);
  const awaitsSummary = (key: string) => client.awaits(key) && candidates.some(item => recordingKey(item.recording) === key);
  return <AiContext.Provider value={{ ...client, ...state, awaitsSummary }}>
    {children}
  </AiContext.Provider>;
}

export function useAi() {
  const context = useContext(AiContext);
  if (!context) throw new Error('AiProvider is missing.');
  return context;
}
