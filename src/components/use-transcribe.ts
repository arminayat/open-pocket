import { useRef } from 'react';
import { Alert } from 'react-native';
import { useTranscription } from '@/contexts/transcription-context';
import type { LocalRecording } from '@/lib/pocket/types';
import { getTranscriptionProvider } from '@/lib/transcription/providers';
import { recordingKey, resumableJob } from '@/lib/transcription/state';
import type { ProviderId } from '@/lib/transcription/types';

/** Asks before audio is uploaded, because every transcription is billed, and then starts it. */
export function useTranscribe(recording: LocalRecording) {
  const transcription = useTranscription();
  const confirming = useRef(false);
  const entry = transcription.entries[recordingKey(recording)];
  const resume = resumableJob(entry);
  const again = entry?.status === 'complete';
  // Only a provider's own jobs can be resumed, never another app's transcript.
  const provider = getTranscriptionProvider(resume ? entry.provider as ProviderId : transcription.selectedProvider);
  const saved = transcription.savedProviders.includes(provider.id);
  const disabled = transcription.loading || transcription.saving || Boolean(transcription.active);

  const confirm = () => {
    if (disabled || !saved || confirming.current) return;
    confirming.current = true;
    const message = resume
      ? `Your audio is already with ${provider.name}. This checks for the result and doesn’t start or bill another transcription.`
      : `This uploads the recording to ${provider.name}, which bills your API account. Keep Open Pocket open until it finishes.${
        again ? '\n\nThe new transcript replaces this one, including what you corrected in it. The old one stays until the new one is here.'
        : entry ? '\n\nThe earlier attempt may already have been billed.' : ''}`;
    const done = () => { confirming.current = false; };
    Alert.alert(resume ? `Resume ${provider.name} transcription?` : `Transcribe ${again ? 'again ' : ''}with ${provider.name}?`, message, [
      { text: 'Cancel', style: 'cancel', onPress: done },
      { text: resume ? 'Resume' : 'Upload & transcribe', onPress: () => { done(); void transcription.start(recording, provider.id, again ? 'again' : 'asked'); } },
    ], { cancelable: true, onDismiss: done });
  };
  return { entry, resume, provider, saved, disabled, confirm };
}
