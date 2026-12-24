import { Stack } from 'expo-router';
import { Screen } from '@/components/screen';
import { TranscriptionSettings } from '@/components/transcription-settings';

export default function TranscriptionScreen() {
  return (
    <Screen subtitle="Open Pocket gives recordings to the app you choose and gets the text back.">
      <Stack.Screen options={{ title: 'Transcription' }} />
      <TranscriptionSettings />
    </Screen>
  );
}
