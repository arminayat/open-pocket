import { Stack } from 'expo-router';
import { Screen } from '@/components/screen';
import { ProviderSettings } from '@/components/transcription/provider-settings';

export default function ProviderScreen() {
  return (
    <Screen subtitle="Recordings are uploaded to the provider you choose, with your own API key. It bills you directly, separately from ChatGPT.">
      <Stack.Screen options={{ title: 'Cloud provider' }} />
      <ProviderSettings />
    </Screen>
  );
}
