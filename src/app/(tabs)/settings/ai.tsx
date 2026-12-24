import { Stack } from 'expo-router';
import { AiSettings } from '@/components/ai-settings';
import { Screen } from '@/components/screen';

export default function AiScreen() {
  return (
    <Screen subtitle="Choose who writes titles, summaries and to-dos from your transcripts, and how.">
      <Stack.Screen options={{ title: 'Summaries' }} />
      <AiSettings />
    </Screen>
  );
}
