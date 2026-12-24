import { useEffect, useEffectEvent } from 'react';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import type { LocalRecording } from '@/lib/pocket/types';
import type { TranscriptionController } from '@/lib/transcription/controller';
import { collectTexts, shelf } from '@/lib/transcription/shortcuts';
import type { TranscriptEntry } from '@/lib/transcription/state';
import { recorderService } from '../../modules/pocket-recorder';

interface Source {
  ready: boolean;
  appActive: boolean;
  library: LocalRecording[];
  dictations: ReadonlySet<string>;
  forgotten: ReadonlySet<string>;
  entries: Record<string, TranscriptEntry>;
  adoptText: TranscriptionController['adoptText'];
}

/**
 * The actions "Get Recording" and "Save Transcript" work while the app isn't running, so the app leaves a list of its
 * recordings for the first one and collects what the second one saved.
 */
export function useShortcuts(source: Source) {
  const exchange = useEffectEvent(async () => {
    const { ready, library, entries, dictations, forgotten, adoptText } = source;
    if (!recorderService || !ready) return;
    await collectTexts(await recorderService.texts(), library, forgotten, { adopt: adoptText, done: recorderService.textAdopted });
    await recorderService.shelve(shelf(library, entries, dictations));
  });
  const attempt = useEffectEvent(() => { void exchange().catch(cause => diagnostics.log('shortcuts', safeErrorMessage(cause))); });
  // Collecting changes a transcript, which runs this again; by then there is nothing left to collect.
  useEffect(() => {
    if (!source.ready) return;
    const timer = setTimeout(() => attempt(), 400);
    return () => clearTimeout(timer);
  }, [source.ready, source.appActive, source.library, source.dictations, source.forgotten, source.entries]);
  useEffect(() => {
    const subscription = recorderService?.addListener('onText', () => attempt());
    return () => subscription?.remove();
  }, []);
}
