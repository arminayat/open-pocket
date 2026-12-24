import { useState } from 'react';
import { Share } from 'react-native';
import { Stack, useLocalSearchParams, useRouter } from 'expo-router';
import { Card } from 'heroui-native';
import { Screen } from '@/components/screen';
import { TranscriptList } from '@/components/transcript/transcript-list';
import { useCopy } from '@/components/use-copy';
import { useTranscribe } from '@/components/use-transcribe';
import { WordFixer } from '@/components/word-fixer';
import { useAi } from '@/contexts/ai-context';
import { usePocket } from '@/contexts/pocket-context';
import { summaryFor } from '@/lib/ai/auto';
import { latestCopy, recordingDay, recordingTime } from '@/lib/pocket/recording-list';
import type { LocalRecording } from '@/lib/pocket/types';
import { readableText } from '@/lib/transcription/lines';
import { sourceName } from '@/lib/transcription/providers';

function TranscriptPage({ recording, openAt }: { recording: LocalRecording; openAt?: number }) {
  const pocket = usePocket();
  const ai = useAi();
  const router = useRouter();
  const { entry, saved, provider, confirm } = useTranscribe(recording);
  const [fixing, setFixing] = useState(false);
  const text = entry?.status === 'complete' && entry.text?.trim() ? readableText({ ...entry, text: entry.text }, true) : '';
  const { copy } = useCopy(text);
  const title = summaryFor(pocket.library, ai.entries, recording.id)?.title;
  const when = `${recordingDay(recording)}, ${recordingTime(recording)}`;
  // Its progress is on the recording's page, which may not be underneath when a search led here.
  const again = () => { router.dismissTo({ pathname: '/recordings/[id]', params: { id: recording.id } }); setTimeout(confirm, 600); };
  // A sheet would open behind this page.
  const elsewhere = () => router.dismissTo({ pathname: '/recordings/[id]', params: { id: recording.id, choose: 'app' } });
  return <>
    <Stack.Toolbar placement="left">
      <Stack.Toolbar.Button icon="xmark" accessibilityLabel="Close" onPress={() => router.back()} />
    </Stack.Toolbar>
    {Boolean(text) && <Stack.Toolbar placement="right">
      <Stack.Toolbar.Menu icon="ellipsis" accessibilityLabel="More">
        <Stack.Toolbar.MenuAction icon="doc.on.doc" onPress={copy}>Copy transcript</Stack.Toolbar.MenuAction>
        <Stack.Toolbar.MenuAction icon="square.and.arrow.up" onPress={() => void Share.share({ message: text })}>Share as text</Stack.Toolbar.MenuAction>
        <Stack.Toolbar.MenuAction icon="character.cursor.ibeam" onPress={() => setFixing(true)}>Fix a word everywhere</Stack.Toolbar.MenuAction>
        <Stack.Toolbar.MenuAction icon="arrow.clockwise" hidden={!saved || Boolean(recording.textOnly)} onPress={again}>{`Transcribe again with ${provider.name}`}</Stack.Toolbar.MenuAction>
        <Stack.Toolbar.MenuAction icon="square.grid.2x2" hidden={Boolean(recording.textOnly)} onPress={elsewhere}>Use another app…</Stack.Toolbar.MenuAction>
      </Stack.Toolbar.Menu>
    </Stack.Toolbar>}
    {entry?.status === 'complete' && text
      ? <TranscriptList recording={recording} entry={{ ...entry, text: entry.text! }} title={title ?? when} openAt={openAt}
        details={[title ? when : null, `Transcribed by ${sourceName(entry.provider)}`].filter(Boolean).join(' · ')}
        onTranscribeAgain={saved ? again : undefined} />
      : <Unavailable />}
    <WordFixer visible={fixing} onClose={() => setFixing(false)} />
  </>;
}

function Unavailable() {
  return <Screen><Card><Card.Body className="gap-2"><Card.Title>No transcript</Card.Title>
    <Card.Description>This recording has no transcript on this iPhone.</Card.Description></Card.Body></Card></Screen>;
}

export default function TranscriptScreen() {
  const { id, line } = useLocalSearchParams<{ id: string; line?: string }>();
  const { library } = usePocket();
  const recording = latestCopy(library, id);
  return recording ? <TranscriptPage recording={recording} openAt={line ? Number(line) : undefined} /> : <Unavailable />;
}
