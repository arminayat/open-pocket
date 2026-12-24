import { useState } from 'react';
import { View } from 'react-native';
import { ListGroup, Separator, useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { Icon } from '@/components/icon';
import { ActionButton } from '@/components/action-button';
import { Section } from '@/components/settings-parts';
import { WordFixer } from '@/components/word-fixer';
import { useTranscription } from '@/contexts/transcription-context';
import { activeCorrections } from '@/lib/transcription/corrections';

/** Words and names the person corrected, which every new transcript gets right. */
export function CorrectedWords() {
  const { corrections, removeCorrection } = useTranscription();
  const muted = useThemeColor('muted');
  const [adding, setAdding] = useState(false);
  const active = activeCorrections(corrections);
  return (
    <Section title="Corrected words" intro={active.length ? undefined : 'Names and terms that are often heard wrong. Every new transcript gets them right.'}
      footer={active.length ? 'Applied to every new transcript. Removing one changes nothing in the ones you have.' : undefined}>
      {active.length > 0 && <ListGroup>
        {active.map(({ wrong, right }, index) => <View key={wrong}>
          {index > 0 && <Separator className="mx-4" />}
          <ListGroup.Item accessible={false}>
            <ListGroup.ItemContent>
              <ListGroup.ItemTitle>{right || 'Removed'}</ListGroup.ItemTitle>
              <ListGroup.ItemDescription>instead of “{wrong}”</ListGroup.ItemDescription>
            </ListGroup.ItemContent>
            <ListGroup.ItemSuffix>
              <Button isIconOnly size="sm" variant="ghost" className="-my-2 -mr-2" accessibilityLabel={`Stop correcting ${wrong}`} onPress={() => void removeCorrection(wrong)}>
                <Icon name="close" size={20} color={muted} />
              </Button>
            </ListGroup.ItemSuffix>
          </ListGroup.Item>
        </View>)}
      </ListGroup>}
      <View className="items-start pt-1"><ActionButton icon="add" label="Add a word" onPress={() => setAdding(true)} /></View>
      <WordFixer visible={adding} onClose={() => setAdding(false)} />
    </Section>
  );
}
