import { useState } from 'react';
import { View } from 'react-native';
import { ActionButton } from '@/components/action-button';
import { AppText } from '@/components/screen';
import { ChoiceList } from '@/components/settings-parts';
import { Sheet, SheetLead } from '@/components/sheet';
import { useAi } from '@/contexts/ai-context';
import { getAiProvider } from '@/lib/ai/providers';
import { allStyles, BUILT_IN_STYLES, MAX_STYLES, styleById, type SummaryStyle } from '@/lib/ai/styles';
import { newStyle, StyleEditor } from './style-editor';

/** What each style is for: the note of a built-in one, the beginning of an own one's instructions. */
export const styleNote = (style: { id: string; instructions: string }) =>
  BUILT_IN_STYLES.find(item => item.id === style.id)?.note ?? style.instructions.replace(/\s+/g, ' ').slice(0, 80);

/** Asks how the summary should be written, and says what is sent, because each one may be billed. */
export function SummarySheet({ again, visible, onOpen, onClose, onWrite }:
  { again: boolean; visible: boolean; onOpen(): void; onClose(): void; onWrite(style: string): void }) {
  const ai = useAi();
  const [chosen, setChosen] = useState<string | null>(null);
  /** The style being written. This sheet makes room for the editor and comes back afterwards. */
  const [fresh, setFresh] = useState<SummaryStyle | null>(null);
  const provider = getAiProvider(ai.selectedProvider);
  const style = styleById(ai.styles, chosen ?? undefined).id;
  const close = () => { setChosen(null); onClose(); };
  const finish = (saved: boolean) => {
    if (saved && fresh) setChosen(fresh.id);
    setFresh(null);
    onOpen();
  };
  return <>
    <Sheet title={again ? 'Rewrite the summary' : 'Write a summary'} visible={visible} onClose={close}
      secondary={{ label: 'Cancel', onPress: close }}
      primary={{ label: again ? 'Rewrite' : 'Write summary', onPress: () => { close(); onWrite(style); } }}>
      <SheetLead>{provider.name} reads the transcript, never the audio.</SheetLead>
      <ChoiceList label="styles" selected={style} onSelect={setChosen}
        items={allStyles(ai.styles.own).map(item => ({ id: item.id, title: item.name, description: styleNote(item) }))} />
      {ai.styles.own.length < MAX_STYLES && <View className="items-start">
        <ActionButton icon="add" label="Your own style" onPress={() => { close(); setFresh(newStyle()); }} />
      </View>}
      <AppText className="text-xs leading-5 text-muted">{provider.billing}{again ? ' The current summary is replaced.' : ''}</AppText>
    </Sheet>
    {fresh && <StyleEditor key={fresh.id} style={fresh} isNew onClose={finish} />}
  </>;
}
