import { useState } from 'react';
import { Share, View } from 'react-native';
import { Stack, useLocalSearchParams, useRouter } from 'expo-router';
import { Card, Spinner, useThemeColor } from 'heroui-native';
import * as Sharing from 'expo-sharing';
import { usePocket } from '@/contexts/pocket-context';
import { useTranscription } from '@/contexts/transcription-context';
import { useAi } from '@/contexts/ai-context';
import { useNotes } from '@/contexts/notes-context';
import { Icon } from '@/components/icon';
import { AppText, Screen } from '@/components/screen';
import { RecordingPlayer } from '@/components/recording-player';
import { ActionButton } from '@/components/action-button';
import { RecordingNotes } from '@/components/recording-notes';
import { RecordingSummary } from '@/components/recording-summary';
import { RecordingTranscript } from '@/components/recording-transcript';
import { useDeleteRecordings } from '@/components/use-delete-recordings';
import { safeErrorMessage } from '@/lib/diagnostics';
import { shareText } from '@/lib/export/share-text';
import { formatDuration, latestCopy, mergeRecordings, recordingDay, recordingTime } from '@/lib/pocket/recording-list';
import type { LocalRecording } from '@/lib/pocket/types';
import { recordingKey } from '@/lib/transcription/state';

const PARTS = { summary: RecordingSummary, notes: RecordingNotes, transcript: RecordingTranscript };

/** A link can bring another recording to the page that is open. Nothing of the first one may stay on it. */
export default function RecordingScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  return <RecordingPage key={id} id={id} />;
}

function RecordingPage({ id }: { id: string }) {
  const pocket = usePocket();
  const transcription = useTranscription();
  const ai = useAi();
  const notes = useNotes();
  const router = useRouter();
  const remove = useDeleteRecordings();
  const muted = useThemeColor('muted');
  const [shareError, setShareError] = useState<string | null>(null);
  const recording = mergeRecordings(pocket.recordings, pocket.library).find(item => item.id === id);
  const file = latestCopy(pocket.library, id);

  if (!recording) {
    return (
      <Screen>
        <Stack.Screen options={{ title: 'Recording' }} />
        {pocket.busy === 'loading' ? <Spinner /> : <Card><Card.Body className="gap-2"><Card.Title>Recording unavailable</Card.Title>
          <Card.Description>It was deleted, or it is no longer on Pocket or this iPhone.</Card.Description></Card.Body></Card>}
      </Screen>
    );
  }
  const key = file && recordingKey(file);
  const summary = key ? ai.entries[key] : undefined;
  const note = key ? notes.entries[key]?.text : undefined;
  const entry = key ? transcription.entries[key] : undefined;
  const transcript = entry?.status === 'complete' && entry.text?.trim() ? { ...entry, text: entry.text } : undefined;
  const title = summary?.title;
  const when = `${recordingDay(recording)} · ${recordingTime(recording)}`;
  const downloading = pocket.progress?.recordingId === id;
  const audio = file && !file.textOnly ? file : undefined;
  const hasText = Boolean(summary || note?.trim() || transcript);
  // Getting a transcript is the next step while there is none, and without one nothing can be summarized.
  const parts: (keyof typeof PARTS)[] = transcript ? ['summary', 'notes', 'transcript'] : summary ? ['transcript', 'summary', 'notes'] : ['transcript', 'notes'];

  const shareAudio = async (local: LocalRecording) => {
    setShareError(null);
    try {
      if (!(await Sharing.isAvailableAsync())) throw new Error('Sharing is unavailable on this device.');
      await Sharing.shareAsync(local.uri, { mimeType: 'audio/mpeg', UTI: 'public.mp3' });
    } catch (error) { setShareError(safeErrorMessage(error)); }
  };
  return (
    <Screen subtitle={`${title ? when : recordingDay(recording)} · ${formatDuration(recording.durationSeconds)}`}>
      <Stack.Screen options={{ title: title ?? recordingTime(recording) }} />
      <Stack.Toolbar placement="right">
        <Stack.Toolbar.Menu icon="square.and.arrow.up" accessibilityLabel="Share" hidden={!audio && !hasText}>
          <Stack.Toolbar.MenuAction icon="waveform" hidden={!audio} onPress={() => { if (audio) void shareAudio(audio); }}>Share audio (MP3)</Stack.Toolbar.MenuAction>
          <Stack.Toolbar.MenuAction icon="text.alignleft" hidden={!hasText}
            onPress={() => void Share.share({ message: shareText({ title, when, summary, notes: note, transcript }) })}>Share text</Stack.Toolbar.MenuAction>
        </Stack.Toolbar.Menu>
        <Stack.Toolbar.Menu icon="ellipsis" accessibilityLabel="More">
          <Stack.Toolbar.MenuAction icon="trash" destructive onPress={() => remove([recording], () => router.back())}>Delete…</Stack.Toolbar.MenuAction>
        </Stack.Toolbar.Menu>
      </Stack.Toolbar>
      {shareError && <AppText className="text-sm text-danger">{shareError}</AppText>}
      {transcription.error && <View className="items-start gap-2">
        <AppText className="text-sm text-danger" accessibilityRole="alert">{transcription.error}</AppText>
        <ActionButton icon="close" label="Dismiss" onPress={transcription.clearError} />
      </View>}
      {!file && <Card><Card.Body className="flex-row items-center gap-3" accessibilityLiveRegion="polite">
        {downloading && <Spinner size="sm" />}
        <Card.Description className="flex-1">
          {downloading ? 'Saving to this iPhone…' : pocket.settings.autoDownload ? 'Still on your Pocket. It arrives by itself when your Pocket is near.' : 'Still on your Pocket. “Get new recordings” is off in Settings.'}
        </Card.Description>
        {!downloading && pocket.device && <ActionButton icon="download-outline" label="Save now" isDisabled={Boolean(pocket.busy || pocket.recording)}
          onPress={() => void pocket.download(recording, 'bluetooth')} />}
      </Card.Body></Card>}
      {audio && <RecordingPlayer key={audio.uri} recording={audio} />}
      {file?.textOnly && <View className="flex-row items-center gap-2">
        <Icon name="document-text-outline" size={16} color={muted} />
        <AppText className="flex-1 text-sm text-muted">The audio was deleted. The text is kept.</AppText>
      </View>}
      {file && parts.map(name => {
        const Part = PARTS[name];
        return <Card key={name}><Card.Body><Part recording={file} /></Card.Body></Card>;
      })}
    </Screen>
  );
}
