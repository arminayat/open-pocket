import { useState } from 'react';
import { Alert, useWindowDimensions, View } from 'react-native';
import { ListGroup, Separator, useThemeColor } from 'heroui-native';
import * as Clipboard from 'expo-clipboard';
import { File } from 'expo-file-system';
import * as Sharing from 'expo-sharing';
import { Icon, type IconName } from '@/components/icon';
import { AppText, useLargeText } from '@/components/screen';
import { Sheet, SheetLead } from '@/components/sheet';
import { HexSheet } from '@/components/transcription/hex-sheet';
import { usePocket } from '@/contexts/pocket-context';
import { useTranscription } from '@/contexts/transcription-context';
import type { LocalRecording } from '@/lib/pocket/types';
import { importTranscript } from '@/lib/transcription/import-text';
import type { TranscriptText } from '@/lib/transcription/lines';
import { recordingKey } from '@/lib/transcription/state';

const MAX_BYTES = 8_000_000;

/** How a text begins, in one line. */
function beginning(text: string): string {
  const line = text.slice(0, 200).replace(/\s+/g, ' ').trim();
  return line.length > 120 ? `${line.slice(0, 120).trimEnd()}…` : line;
}

/** Transcripts from the apps a person already uses, instead of a cloud provider with a key. */
export function OtherWays({ recording, visible, onClose, onDone }:
  { recording: LocalRecording; visible: boolean; onClose(): void; onDone(): void }) {
  const { transcriber } = usePocket();
  const transcription = useTranscription();
  const [muted, foreground] = useThemeColor(['muted', 'foreground']);
  const largeText = useLargeText();
  const textScale = Math.max(1, useWindowDimensions().fontScale);
  const [problem, setProblem] = useState<string | null>(null);
  const [hex, setHex] = useState(false);

  const entry = transcription.entries[recordingKey(recording)];
  const replaces = entry?.status === 'complete' && Boolean(entry.text?.trim());

  const save = async (transcript: TranscriptText) => {
    if (await transcription.setTranscript(recording, transcript, { source: 'other', model: 'Text' })) { setProblem(null); onDone(); }
  };
  const use = async (raw: string) => {
    const transcript = importTranscript(raw);
    if (!transcript.text) { setProblem('There is no text in it.'); return; }
    if (!replaces) { await save(transcript); return; }
    // How it begins shows whether it's the right text: something else may be on the clipboard.
    Alert.alert('Replace the transcript?', `“${beginning(transcript.text)}”\n\nThe new transcript replaces this one, including what you corrected in it.`, [
      { text: 'Cancel', style: 'cancel' },
      { text: 'Replace', style: 'destructive', onPress: attempt(() => save(transcript), 'The text could not be used.') },
    ]);
  };
  const attempt = (work: () => Promise<void>, message: string) => () => { setProblem(null); void work().catch(() => setProblem(message)); };
  const shareAudio = attempt(async () => { await Sharing.shareAsync(recording.uri, { mimeType: 'audio/mpeg', UTI: 'public.mp3' }); },
    'The audio could not be shared.');
  const chooseFile = attempt(async () => {
    const picked = await File.pickFileAsync({ mimeTypes: ['text/*', 'application/x-subrip'] });
    if (picked.canceled) return;
    if (picked.result.size > MAX_BYTES) { setProblem('That file is too large for a transcript.'); return; }
    await use(await picked.result.text());
  }, 'That file could not be read.');

  const row = (icon: IconName, title: string, description: string, onPress?: () => void, button?: React.ReactNode) => (
    <ListGroup.Item accessible={Boolean(onPress)} accessibilityRole={onPress ? 'button' : undefined} onPress={onPress}>
      <ListGroup.ItemPrefix><Icon name={icon} size={20} color={muted} /></ListGroup.ItemPrefix>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>{title}</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>{description}</ListGroup.ItemDescription>
        {largeText && button && <View className="items-start pt-2">{button}</View>}
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix>{button && !largeText ? button : onPress ? undefined : <View />}</ListGroup.ItemSuffix>
    </ListGroup.Item>
  );
  return <>
    <Sheet title="Use another app" visible={visible} onClose={onClose}>
      <SheetLead>Transcribe it where you like, and bring the text back.{replaces ? ' It replaces the transcript you have now.' : ''}</SheetLead>
      <ListGroup>
        {transcriber ? row('laptop-outline', 'Hex on your Mac', replaces ? `On ${transcriber.name || 'your Mac'}, open this recording and choose Transcribe again with Hex.`
          : `On. ${transcriber.name || 'Your Mac'} transcribes new recordings, and the text arrives by itself.`)
          : row('laptop-outline', 'Hex on your Mac', 'Free and private. See how to set it up.', () => { onClose(); setHex(true); })}
        <Separator className="mx-4" />
        {row('share-outline', 'Share the audio', 'Open this recording in a transcription app on this iPhone.', shareAudio)}
        <Separator className="mx-4" />
        {row('clipboard-outline', 'Paste the transcript', 'Copy the text in the other app first.', undefined,
          // iOS draws this button, and leaves it empty when the label doesn't fit.
          Clipboard.isPasteButtonAvailable ? <Clipboard.ClipboardPasteButton displayMode="labelOnly"
            style={{ width: Math.min(92 * textScale, 260), height: 36 * textScale }}
            acceptedContentTypes={['plain-text']} backgroundColor={foreground}
            onPress={data => { if (data.type === 'text') attempt(() => use(data.text), 'The text could not be used.')(); }} /> : undefined)}
        <Separator className="mx-4" />
        {row('document-text-outline', 'Choose a file', 'A text or subtitle file. Times and names in it are kept.', chooseFile)}
      </ListGroup>
      {(problem ?? transcription.error) && <AppText className="text-sm text-danger" accessibilityRole="alert">{problem ?? transcription.error}</AppText>}
    </Sheet>
    <HexSheet visible={hex} onClose={() => setHex(false)} />
  </>;
}
