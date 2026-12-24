import { Alert } from 'react-native';
import { useAi } from '@/contexts/ai-context';
import { useTranscription } from '@/contexts/transcription-context';
import { countWord, type Correction } from '@/lib/transcription/corrections';

/** `5 times in 3 recordings` */
export function wordCount({ times, recordings }: { times: number; recordings: number }): string {
  return `${times === 1 ? 'once' : `${times} times`} in ${recordings === 1 ? 'one recording' : `${recordings} recordings`}`;
}

/** Corrects a word in every transcript, title and summary, and in transcripts still to come. */
export function useFixWord() {
  const transcription = useTranscription();
  const ai = useAi();
  const count = (correction: Correction) => countWord([
    ...Object.values(transcription.entries).flatMap(entry => entry.status === 'complete' ? [[entry.recordingKey, entry.text!] as const] : []),
    ...Object.values(ai.entries).flatMap(entry => [[entry.recordingKey, entry.title] as const, [entry.recordingKey, entry.summary] as const]),
  ], correction);
  const fix = async (correction: Correction) => {
    const transcripts = await transcription.correctEverywhere(correction);
    return (await ai.correctEverywhere(correction)) && transcripts;
  };
  /** After one place was corrected by hand: the same word may be wrong elsewhere too. */
  const offer = (correction: Correction) => {
    const { times, recordings } = count(correction);
    const places = `${times === 1 ? 'one more place' : `${times} more places`} in ${recordings === 1 ? 'one recording' : `${recordings} recordings`}`;
    Alert.alert(`Change “${correction.wrong}” to “${correction.right}” everywhere?`,
      times ? `That changes ${places}, and every new transcript.` : 'That corrects it in every new transcript too.', [
        { text: 'Only here', style: 'cancel' },
        { text: 'Everywhere', isPreferred: true, onPress: () => void fix(correction) },
      ]);
  };
  return { count, fix, offer };
}
