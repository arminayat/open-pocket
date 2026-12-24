import { useState } from 'react';
import { View } from 'react-native';
import { Card, Spinner, useThemeColor } from 'heroui-native';
import { useRouter } from 'expo-router';
import { EnrichedMarkdownText } from 'react-native-enriched-markdown';
import { Button } from '@/components/button';
import { Icon } from '@/components/icon';
import { ActionButton } from '@/components/action-button';
import { useConnected } from '@/components/ai-settings';
import { useNoteMarkdownStyle } from '@/components/note-editor';
import { AppText } from '@/components/screen';
import { SummarySheet } from '@/components/summary/summary-sheet';
import { TodoList } from '@/components/summary/todo-list';
import { useAi } from '@/contexts/ai-context';
import { useTranscription } from '@/contexts/transcription-context';
import { getAiProvider, writerName } from '@/lib/ai/providers';
import { splitTodos } from '@/lib/ai/todos';
import type { LocalRecording } from '@/lib/pocket/types';
import { readableText } from '@/lib/transcription/lines';
import { recordingKey } from '@/lib/transcription/state';

/** An AI-written title, summary and to-dos from the transcript. Read-only: it is generated, never typed. */
export function RecordingSummary({ recording }: { recording: LocalRecording }) {
  const ai = useAi();
  const transcription = useTranscription();
  const router = useRouter();
  const [muted, foreground] = useThemeColor(['muted', 'foreground']);
  const { style } = useNoteMarkdownStyle();
  const [choosing, setChoosing] = useState(false);
  const key = recordingKey(recording);
  const entry = ai.entries[key];
  const transcript = transcription.entries[key];
  const hasText = transcript?.status === 'complete' && Boolean(transcript.text?.trim());
  const provider = getAiProvider(ai.selectedProvider);
  const connected = useConnected(provider.id);
  const active = ai.active?.recordingKey === key;
  const busy = ai.loading || ai.saving || Boolean(ai.active);
  const failure = ai.failures[key];
  const { body, todos } = splitTodos(entry?.summary ?? '');
  const write = (chosen: string) => {
    // With the speakers' names, so the summary says who said what.
    if (transcript?.text) void ai.generate(recording, readableText({ ...transcript, text: transcript.text }), chosen);
  };

  return (
    <View className="gap-3">
      <View className="flex-row items-center gap-2">
        <Card.Title className="flex-1">Summary</Card.Title>
        {entry && connected && hasText && !active
          ? <Button isIconOnly size="sm" variant="ghost" className="-my-2 -mr-2" isDisabled={busy} accessibilityLabel="Rewrite summary" onPress={() => setChoosing(true)}>
            <Icon name="refresh" size={20} color={foreground} />
          </Button>
          : <Icon name="sparkles-outline" size={16} color={muted} />}
      </View>
      {active ? <>
        <View className="flex-row items-center gap-2" accessibilityLiveRegion="polite" accessibilityState={{ busy: true }}>
          <Spinner size="sm" /><AppText className="flex-1 text-sm text-muted">Writing with {provider.name}…</AppText>
        </View>
        <View className="items-start"><ActionButton icon="close" label="Cancel" onPress={ai.cancel} /></View>
      </> : <>
        {entry ? <>
          {Boolean(body) && <EnrichedMarkdownText markdown={body} markdownStyle={style} />}
          {todos.length > 0 && <TodoList recording={recording} title={entry.title} todos={todos} />}
          <AppText className="text-xs text-muted">Written by {writerName(entry)}</AppText>
        </> : <AppText className="text-sm leading-5 text-muted">{hasText && !connected
          ? 'ChatGPT, Claude, OpenAI or OpenRouter can write a title, a summary and to-dos from the transcript.'
          : 'A title, summary and to-dos written from the transcript.'}</AppText>}
        {failure && <AppText className="text-sm text-danger" accessibilityRole="alert">{failure}</AppText>}
        {hasText && (connected
          ? !entry && <View className="items-start"><ActionButton icon="sparkles-outline" isDisabled={busy}
              label={`Summarize with ${provider.name}`} onPress={() => setChoosing(true)} /></View>
          : !entry && <View className="items-start"><ActionButton icon="settings-outline" label="Set up summaries" onPress={() => router.push('/settings/ai')} /></View>)}
      </>}
      <SummarySheet again={Boolean(entry)} visible={choosing} onOpen={() => setChoosing(true)} onClose={() => setChoosing(false)} onWrite={write} />
    </View>
  );
}
