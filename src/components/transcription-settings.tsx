import { View } from 'react-native';
import { useRouter } from 'expo-router';
import { ListGroup } from 'heroui-native';
import { ErrorRow, Section } from '@/components/settings-parts';
import { AppsSection } from '@/components/transcription/apps-section';
import { CorrectedWords } from '@/components/transcription/corrected-words';
import { usePocket } from '@/contexts/pocket-context';
import { useTranscription } from '@/contexts/transcription-context';
import { knownModels } from '@/lib/transcription/models';
import { getTranscriptionProvider } from '@/lib/transcription/providers';

/** `Deepgram · Nova 3 · Automatic`, or nothing while no key is saved. */
function useCloudStatus(): string | null {
  const { selectedProvider, selectedModels, savedProviders, autoTranscribe } = useTranscription();
  if (!savedProviders.includes(selectedProvider)) return null;
  const model = selectedModels[selectedProvider];
  return [getTranscriptionProvider(selectedProvider).name, knownModels(selectedProvider).find(item => item.id === model)?.label ?? model,
    ...(autoTranscribe ? ['Automatic'] : [])].filter(Boolean).join(' · ');
}

/** The Settings row; the apps and the cloud provider live on their own pages. */
export function TranscriptionRow() {
  const { loading } = useTranscription();
  const { transcriber } = usePocket();
  const router = useRouter();
  const cloud = useCloudStatus();
  return (
    <ListGroup.Item accessibilityRole="button" onPress={() => router.push('/settings/transcription')}>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Transcription</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>{loading ? 'Loading…'
          : [...(transcriber ? [`Hex on ${transcriber.name || 'your Mac'}`] : []), ...(cloud ? [cloud] : [])].join(' · ') || 'Hex, other apps or a cloud provider'}</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix />
    </ListGroup.Item>
  );
}

/** The Transcription page: the apps a person already has first, then a cloud provider with their own key. */
export function TranscriptionSettings() {
  const { error, clearError } = useTranscription();
  const router = useRouter();
  const cloud = useCloudStatus();
  return (
    <View className="gap-6">
      {error && <ErrorRow message={error} onDismiss={clearError} />}
      <AppsSection />
      <Section title="Cloud">
        <ListGroup>
          <ListGroup.Item accessibilityRole="button" onPress={() => router.push('/settings/provider')}>
            <ListGroup.ItemContent>
              <ListGroup.ItemTitle>Cloud provider</ListGroup.ItemTitle>
              <ListGroup.ItemDescription>{cloud ?? 'With your own API key'}</ListGroup.ItemDescription>
            </ListGroup.ItemContent>
            <ListGroup.ItemSuffix />
          </ListGroup.Item>
        </ListGroup>
      </Section>
      <CorrectedWords />
    </View>
  );
}
