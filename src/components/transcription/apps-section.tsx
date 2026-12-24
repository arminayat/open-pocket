import { useState } from 'react';
import { Linking, View } from 'react-native';
import { ListGroup, Separator, useThemeColor } from 'heroui-native';
import { Icon } from '@/components/icon';
import { Section } from '@/components/settings-parts';
import { Sheet, SheetLead, SheetStep } from '@/components/sheet';
import { usePocket } from '@/contexts/pocket-context';
import { HexSheet } from './hex-sheet';

/** Transcripts from apps the person already has: Open Pocket passes recordings on and takes the text back. */
export function AppsSection() {
  const { transcriber } = usePocket();
  const [muted, success] = useThemeColor(['muted', 'success']);
  const [hex, setHex] = useState(false);
  const [shortcuts, setShortcuts] = useState(false);
  return (
    <Section title="Apps you already use">
      <ListGroup>
        <ListGroup.Item accessibilityRole="button" onPress={() => setHex(true)}>
          <ListGroup.ItemPrefix><Icon name="laptop-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>Hex on your Mac</ListGroup.ItemTitle>
            <ListGroup.ItemDescription>{transcriber ? `${transcriber.name || 'Your Mac'} transcribes new recordings` : 'Free and private. Transcribes new recordings by itself'}</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix>{transcriber && <Icon name="checkmark-circle" size={20} color={success} />}</ListGroup.ItemSuffix>
        </ListGroup.Item>
        <Separator className="mx-4" />
        <ListGroup.Item accessibilityRole="button" onPress={() => setShortcuts(true)}>
          <ListGroup.ItemPrefix><Icon name="layers-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>Shortcuts</ListGroup.ItemTitle>
            <ListGroup.ItemDescription>Apple’s Transcribe Audio, or any app with an action</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix />
        </ListGroup.Item>
        <Separator className="mx-4" />
        <ListGroup.Item>
          <ListGroup.ItemPrefix><Icon name="share-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>Any other app</ListGroup.ItemTitle>
            <ListGroup.ItemDescription>In a recording, tap Use another app. Share the audio, then paste the text.</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix><View /></ListGroup.ItemSuffix>
        </ListGroup.Item>
      </ListGroup>
      <HexSheet visible={hex} onClose={() => setHex(false)} />
      <Sheet title="Shortcuts" visible={shortcuts} onClose={() => setShortcuts(false)}
        primary={{ label: 'Open Shortcuts', onPress: () => { setShortcuts(false); void Linking.openURL('shortcuts://create-shortcut'); } }}>
        <SheetLead>A shortcut with three actions transcribes your newest recording. Run it yourself, or every evening with an automation.</SheetLead>
        <View className="gap-4 pt-1">
          <SheetStep number={1}>Get Recording, from Open Pocket.</SheetStep>
          <SheetStep number={2}>Transcribe Audio, from Apple. Any other app’s action works too.</SheetStep>
          <SheetStep number={3}>Save Transcript, from Open Pocket.</SheetStep>
        </View>
      </Sheet>
    </Section>
  );
}
