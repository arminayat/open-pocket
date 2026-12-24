import { useState } from 'react';
import { View } from 'react-native';
import { Input, TextField } from 'heroui-native';
import { KeyboardAwareScrollView } from 'react-native-keyboard-controller';
import { ActionButton } from '@/components/action-button';
import { EditorSheet } from '@/components/editor-sheet';
import { AppText } from '@/components/screen';
import { MAX_SPEAKER_NAME, speakerName } from '@/lib/transcription/lines';
import { NameChips } from './speakers';

const SUGGESTIONS = 12;

/** Gives a speaker a name, once for the whole transcript. */
export function SpeakerEditor({ speaker, speakers, known, saving, problem, sample, onListen, onCancel, onSave }: {
  speaker: number; speakers: readonly string[] | undefined;
  /** Names from all transcripts, the most used first. */
  known: string[]; saving: boolean; problem: string | null;
  /** Something this speaker said. */
  sample: string; onListen?: () => void; onCancel(): void; onSave(name: string): void;
}) {
  const current = speakers?.[speaker] ?? '';
  const [name, setName] = useState(current);
  const typed = name.trim();
  const others = (speakers ?? []).filter((other, index) => other && index !== speaker);
  const names = [...new Set([...others, ...known])].filter(other => other !== current).slice(0, SUGGESTIONS);
  const note = others.includes(typed) ? `${typed} is already in this transcript. The two become one person.`
    : 'The name appears in the whole transcript, and in the summary the next time it is written.';
  return (
    <EditorSheet title="Who is this?" visible dirty={typed !== current} saving={saving} canSave={typed !== current} problem={problem}
      onCancel={onCancel} onSave={() => onSave(typed)}>
      <KeyboardAwareScrollView bottomOffset={24} keyboardShouldPersistTaps="handled" contentContainerStyle={{ padding: 20, gap: 20 }}>
        <View className="gap-3">
          <AppText className="text-base leading-6 text-muted" numberOfLines={3}>“{sample}”</AppText>
          {onListen && <View className="items-start"><ActionButton icon="play" label={`Listen to ${speakerName(speakers, speaker)}`} onPress={onListen} /></View>}
        </View>
        <TextField><Input value={name} onChangeText={setName} placeholder={speakerName([], speaker)} accessibilityLabel="Name"
          autoCapitalize="words" autoCorrect={false} maxLength={MAX_SPEAKER_NAME} autoFocus clearButtonMode="while-editing"
          returnKeyType="done" onSubmitEditing={() => { if (typed !== current) onSave(typed); }} /></TextField>
        {names.length > 0 && <NameChips selected={typed} onSelect={setName} names={names.map(label => ({ key: label, label }))} />}
        <AppText className="text-xs leading-5 text-muted">{note}</AppText>
      </KeyboardAwareScrollView>
    </EditorSheet>
  );
}
