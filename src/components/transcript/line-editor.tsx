import { useState } from 'react';
import { View } from 'react-native';
import { Input, TextArea, TextField } from 'heroui-native';
import { KeyboardAwareScrollView } from 'react-native-keyboard-controller';
import { Button } from '@/components/button';
import { ActionButton } from '@/components/action-button';
import { EditorSheet } from '@/components/editor-sheet';
import { AppText } from '@/components/screen';
import { clock, MAX_SPEAKER_NAME, speakerName, type TranscriptLine } from '@/lib/transcription/lines';
import { NameChips } from './speakers';

/** Corrects one line: what was said, and who said it. */
export function LineEditor({ line, speakers, count, saving, problem, onListen, onCancel, onSave }: {
  line: TranscriptLine; speakers: readonly string[] | undefined;
  /** How many speakers the transcript has, named or not. */
  count: number; saving: boolean; problem: string | null;
  onListen?: () => void; onCancel(): void; onSave(text: string, speaker: string | number | null): void;
}) {
  const [text, setText] = useState(line.text);
  const [speaker, setSpeaker] = useState<number | null>(line.speaker);
  const [adding, setAdding] = useState(false);
  const [name, setName] = useState('');
  const dirty = text.trim() !== line.text || speaker !== line.speaker || Boolean(name.trim());
  return (
    <EditorSheet title="Edit line" visible dirty={dirty} saving={saving} canSave={dirty} problem={problem} onCancel={onCancel}
      onSave={() => onSave(text, adding && name.trim() ? name : speaker)}>
      <KeyboardAwareScrollView bottomOffset={24} keyboardShouldPersistTaps="handled" contentContainerStyle={{ padding: 20, gap: 24 }}>
        <View className="gap-3">
          {onListen && line.start !== null && <View className="flex-row items-center gap-3">
            <ActionButton icon="play" label="Listen" onPress={onListen} />
            <AppText className="text-xs text-muted">{clock(line.start)}</AppText>
          </View>}
          <TextField><TextArea value={text} onChangeText={setText} accessibilityLabel="What was said" className="min-h-28 px-3 py-3 text-base leading-6" autoFocus /></TextField>
          <AppText className="text-xs leading-5 text-muted">Delete all of it to remove the line.</AppText>
        </View>
        <View className="gap-3">
          <AppText className="text-sm" style={{ fontFamily: 'Inter_600SemiBold' }}>Who said it</AppText>
          <NameChips selected={adding || speaker === null ? undefined : String(speaker)} onSelect={key => { setAdding(false); setName(''); setSpeaker(Number(key)); }}
            names={Array.from({ length: count }, (_, index) => ({ key: String(index), label: speakerName(speakers, index) }))}>
            {!adding && <Button size="sm" variant="ghost" onPress={() => setAdding(true)}>Someone else…</Button>}
          </NameChips>
          {adding && <TextField><Input value={name} onChangeText={setName} placeholder="Name" accessibilityLabel="Name of the speaker"
            autoCapitalize="words" autoCorrect={false} maxLength={MAX_SPEAKER_NAME} autoFocus /></TextField>}
        </View>
      </KeyboardAwareScrollView>
    </EditorSheet>
  );
}
