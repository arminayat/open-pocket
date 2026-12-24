import { ListGroup, Switch } from 'heroui-native';
import { Section } from '@/components/settings-parts';
import { useTranscription } from '@/contexts/transcription-context';
import { TRANSCRIPTION_PROVIDERS } from '@/lib/transcription/providers';
import type { TranscriptionProvider } from '@/lib/transcription/types';

/** Who said what, where the provider can tell; what it costs is said beside the switch. */
export function SpeakersSection({ provider, disabled }: { provider: TranscriptionProvider; disabled: boolean }) {
  const transcription = useTranscription();
  const able = TRANSCRIPTION_PROVIDERS.filter(item => item.speakers).map(item => item.name);
  return (
    <Section title="Speakers" footer={provider.speakers ? 'Name a speaker once, by tapping the name in a transcript.' : undefined}>
      <ListGroup>
        <ListGroup.Item accessible={false}>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>Tell speakers apart</ListGroup.ItemTitle>
            <ListGroup.ItemDescription>{provider.speakers?.note
              ?? `${provider.name} can’t do this. ${able.slice(0, -1).join(', ')} and ${able[able.length - 1]} can.`}</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix>
            <Switch accessibilityLabel="Tell speakers apart" isSelected={Boolean(provider.speakers) && transcription.speakers}
              isDisabled={disabled || !provider.speakers} onSelectedChange={value => void transcription.setSpeakers(provider.id, value)} />
          </ListGroup.ItemSuffix>
        </ListGroup.Item>
      </ListGroup>
    </Section>
  );
}
