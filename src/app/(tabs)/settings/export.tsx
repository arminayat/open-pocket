import { Stack } from 'expo-router';
import { ExportSettings } from '@/components/export/export-settings';
import { Screen } from '@/components/screen';

export default function ExportScreen() {
  return (
    <Screen subtitle="Your recordings in the apps you already use.">
      <Stack.Screen options={{ title: 'Export' }} />
      <ExportSettings />
    </Screen>
  );
}
