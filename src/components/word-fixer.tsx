import { useState } from 'react';
import { View } from 'react-native';
import { Input, Label, TextField } from 'heroui-native';
import { KeyboardAwareScrollView } from 'react-native-keyboard-controller';
import { EditorSheet } from './editor-sheet';
import { AppText } from './screen';
import { useFixWord, wordCount } from './use-fix-word';
import { validCorrection } from '@/lib/transcription/corrections';

/** Corrects a word or name everywhere, and says beforehand how much changes. */
export function WordFixer({ visible, onClose }: { visible: boolean; onClose(): void }) {
  const { count, fix } = useFixWord();
  const [wrong, setWrong] = useState('');
  const [right, setRight] = useState('');
  const [saving, setSaving] = useState(false);
  const correction = { wrong: wrong.trim(), right: right.trim() };
  const valid = validCorrection(correction.wrong, correction.right) && Boolean(correction.right);
  const found = correction.wrong ? count(valid ? correction : { ...correction, right: '\u0000' }) : null;
  const close = () => { setWrong(''); setRight(''); onClose(); };
  const save = async () => {
    setSaving(true);
    const done = await fix(correction);
    setSaving(false);
    if (done) close();
  };
  return (
    <EditorSheet title="Fix a word" visible={visible} dirty={false} saving={saving} canSave={valid} saveLabel="Fix" onCancel={close} onSave={() => void save()}>
      <KeyboardAwareScrollView bottomOffset={24} keyboardShouldPersistTaps="handled" contentContainerStyle={{ padding: 20, gap: 20 }}>
        <TextField><Label>Wrong</Label><Input value={wrong} onChangeText={setWrong} placeholder="Jon" autoFocus autoCapitalize="none" autoCorrect={false} spellCheck={false} maxLength={80} /></TextField>
        <TextField><Label>Right</Label><Input value={right} onChangeText={setRight} placeholder="John" autoCapitalize="none" autoCorrect={false} spellCheck={false} maxLength={80} /></TextField>
        <View className="gap-1" accessibilityLiveRegion="polite">
          {found && <AppText className="text-sm">{found.times ? `“${correction.wrong}” is there ${wordCount(found)}.` : `“${correction.wrong}” isn’t in any recording yet.`}</AppText>}
          <AppText className="text-xs leading-5 text-muted">Changes whole words in transcripts, titles and summaries, and in every new transcript.</AppText>
        </View>
      </KeyboardAwareScrollView>
    </EditorSheet>
  );
}
