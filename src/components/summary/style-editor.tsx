import { useState } from 'react';
import { Alert, View } from 'react-native';
import { Input, Label, TextArea, TextField } from 'heroui-native';
import { randomUUID } from 'expo-crypto';
import { KeyboardAwareScrollView } from 'react-native-keyboard-controller';
import { Button } from '@/components/button';
import { EditorSheet } from '@/components/editor-sheet';
import { AppText } from '@/components/screen';
import { useAi } from '@/contexts/ai-context';
import { MAX_STYLE_INSTRUCTIONS, MAX_STYLE_NAME, type SummaryStyle } from '@/lib/ai/styles';

const EXAMPLE = 'For example: Write bullet points under a heading for each topic. Always list names, prices and dates. End with questions I should ask next time.';

export const newStyle = (): SummaryStyle => ({ id: `own-${randomUUID()}`, name: '', instructions: '' });

/** A summary style in the person's own words. `onClose` says whether it was saved. */
export function StyleEditor({ style, isNew, onClose }: { style: SummaryStyle; isNew: boolean; onClose(saved: boolean): void }) {
  const ai = useAi();
  const [name, setName] = useState(style.name);
  const [instructions, setInstructions] = useState(style.instructions);
  const [saving, setSaving] = useState(false);
  const next = { ...style, name: name.trim(), instructions: instructions.trim() };
  const dirty = next.name !== style.name || next.instructions !== style.instructions;
  const finish = async (work: Promise<boolean>) => { setSaving(true); if (await work) onClose(true); else setSaving(false); };
  const remove = () => Alert.alert(`Delete “${style.name}”?`, 'Summaries written in this style stay.', [
    { text: 'Cancel', style: 'cancel' },
    { text: 'Delete', style: 'destructive', onPress: () => void finish(ai.removeStyle(style.id)) },
  ]);
  return (
    <EditorSheet title={isNew ? 'New style' : 'Edit style'} visible dirty={dirty} saving={saving} canSave={dirty && Boolean(next.name && next.instructions)}
      onCancel={() => onClose(false)} onSave={() => void finish(ai.saveStyle(next))}>
      <KeyboardAwareScrollView bottomOffset={24} keyboardShouldPersistTaps="handled" contentContainerStyle={{ padding: 20, gap: 20 }}>
        <TextField><Label>Name</Label><Input value={name} onChangeText={setName} placeholder="Lecture" maxLength={MAX_STYLE_NAME} autoFocus={isNew} /></TextField>
        <View className="gap-2">
          <TextField><Label>How should it be written?</Label>
            <TextArea value={instructions} onChangeText={setInstructions} placeholder={EXAMPLE} maxLength={MAX_STYLE_INSTRUCTIONS} className="min-h-40 px-3 py-3 text-base leading-6" /></TextField>
          <AppText className="text-xs leading-5 text-muted">Write it the way you’d tell a person. The title and the to-dos come by themselves.</AppText>
        </View>
        {ai.error && <AppText className="text-sm text-danger" accessibilityRole="alert">{ai.error}</AppText>}
        {!isNew && <Button variant="danger-soft" isDisabled={saving} onPress={remove}>Delete style</Button>}
      </KeyboardAwareScrollView>
    </EditorSheet>
  );
}
