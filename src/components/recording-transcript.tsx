import { useEffect, useState } from 'react';
import { Pressable, useWindowDimensions, View } from 'react-native';
import { Card, Spinner, useThemeColor } from 'heroui-native';
import Svg, { Defs, LinearGradient, Rect, Stop } from 'react-native-svg';
import { useLocalSearchParams, useRouter } from 'expo-router';
import { Button } from '@/components/button';
import { Icon } from '@/components/icon';
import { ActionButton } from '@/components/action-button';
import { AppText } from '@/components/screen';
import { OtherWays } from '@/components/transcript/other-ways';
import { useCopy } from '@/components/use-copy';
import { useTranscribe } from '@/components/use-transcribe';
import { useTranscription } from '@/contexts/transcription-context';
import { readableText } from '@/lib/transcription/lines';
import { getTranscriptionProvider } from '@/lib/transcription/providers';
import { recordingKey } from '@/lib/transcription/state';
import type { LocalRecording } from '@/lib/pocket/types';

// Four preview lines (text-sm leading-6); longer transcripts fade out over the last two.
const PREVIEW_LINES = 4;
const LINE_HEIGHT = 24;

/** The card's copy icon; it turns into a checkmark (or alert) after copying. */
function CopyButton({ text }: { text: string }) {
  const { state, copy } = useCopy(text);
  const [foreground, success, danger] = useThemeColor(['foreground', 'success', 'danger']);
  return (
    <Button isIconOnly size="sm" variant="ghost" className="-my-2 -mr-2" accessibilityLiveRegion="polite"
      accessibilityLabel={state === 'copied' ? 'Copied' : state === 'failed' ? 'Copy failed' : 'Copy transcript'}
      onPress={copy}>
      <Icon name={state === 'copied' ? 'checkmark' : state === 'failed' ? 'alert-circle-outline' : 'copy-outline'} size={20}
        color={state === 'copied' ? success : state === 'failed' ? danger : foreground} />
    </Button>
  );
}

/** The beginning of the transcript; a tap anywhere opens all of it. */
function Preview({ text, onOpen }: { text: string; onOpen(): void }) {
  const surface = useThemeColor('surface');
  const line = LINE_HEIGHT * useWindowDimensions().fontScale;
  return <View>
    <Pressable accessibilityRole="button" accessibilityLabel="Open transcript" onPress={onOpen} className="active:opacity-60"
      style={{ maxHeight: PREVIEW_LINES * line, overflow: 'hidden' }}>
      <AppText className="text-sm leading-6" numberOfLines={PREVIEW_LINES + 1}>{text}</AppText>
      <Svg pointerEvents="none" width="100%" height={2 * line} style={{ position: 'absolute', left: 0, right: 0, top: (PREVIEW_LINES - 2) * line }}>
        <Defs>
          <LinearGradient id="transcript-fade" x1="0" y1="0" x2="0" y2="1">
            <Stop offset="0" stopColor={surface} stopOpacity={0} />
            <Stop offset="1" stopColor={surface} stopOpacity={1} />
          </LinearGradient>
        </Defs>
        <Rect width="100%" height="100%" fill="url(#transcript-fade)" />
      </Svg>
    </Pressable>
    <View className="-mb-4 items-center">
      {/* The ghost button's invisible padding would double the card's bottom padding. */}
      <Button size="sm" variant="ghost" onPress={onOpen}>Read and correct</Button>
    </View>
  </View>;
}

export function RecordingTranscript({ recording }: { recording: LocalRecording }) {
  const transcription = useTranscription();
  const router = useRouter();
  const { entry, resume, provider, saved, disabled, confirm } = useTranscribe(recording);
  const [choosing, setChoosing] = useState(false);
  // "Use another app" was chosen on the transcript's own page, which closes first.
  const { choose } = useLocalSearchParams<{ choose?: string }>();
  useEffect(() => {
    if (!choose) return;
    const timer = setTimeout(() => { router.setParams({ choose: undefined }); setChoosing(true); }, 400);
    return () => clearTimeout(timer);
  }, [choose, router]);
  const active = transcription.active?.recordingKey === recordingKey(recording) ? transcription.active : null;
  const complete = entry?.status === 'complete';
  const text = complete && entry.text?.trim() ? readableText({ ...entry, text: entry.text }) : '';
  const open = () => router.push({ pathname: '/recordings/transcript', params: { id: recording.id } });
  const otherApp = <ActionButton icon="apps-outline" label="Use another app" onPress={() => { transcription.clearError(); setChoosing(true); }} />;

  return (
    <View className="gap-3">
      <View className="flex-row items-center justify-between gap-3">
        <Card.Title className="flex-1">Transcript</Card.Title>
        {Boolean(text) && <CopyButton text={text} />}
      </View>
      {active && <>
        <View className="flex-row items-center gap-2" accessibilityLiveRegion="polite" accessibilityState={{ busy: true }}>
          <Spinner size="sm" /><AppText className="flex-1 text-sm text-muted">{active.stage} · {getTranscriptionProvider(active.provider).name}</AppText>
        </View>
        <AppText className="text-xs leading-5 text-muted">Keep Open Pocket open. Cancelling stops waiting; the provider may still process and bill this request.</AppText>
        <View className="items-start"><ActionButton icon="close" label="Cancel transcription" onPress={transcription.cancel} /></View>
      </>}
      {complete && entry.unsaved && !active && <View className="items-start gap-2">
        <AppText className="text-sm text-danger" accessibilityRole="alert">Not saved yet. Save or copy this transcript before closing the app.</AppText>
        <ActionButton icon="save-outline" label="Save transcript" isDisabled={disabled} onPress={() => void transcription.start(recording)} />
      </View>}
      {text ? <Preview text={text} onOpen={open} />
        : complete && !active ? <>
          <AppText className="text-sm text-muted">No words were found in this recording.</AppText>
          {!recording.textOnly && <View className="flex-row flex-wrap gap-2">
            {saved && <ActionButton icon="refresh" label="Transcribe again" isDisabled={disabled} onPress={confirm} />}
            {otherApp}
          </View>}
        </> : !active && (recording.textOnly ? <AppText className="text-sm text-muted">The audio was deleted before it was transcribed.</AppText> : <>
          {entry?.status === 'pending' && <AppText className="text-sm text-muted">Transcription interrupted. {resume ? `Resume the ${provider.name} job without uploading again.` : 'You can try again; the previous attempt may already have been billed.'}</AppText>}
          {entry?.error && <AppText className="text-sm text-danger" accessibilityRole="alert">{entry.error}</AppText>}
          {!entry && !saved && <AppText className="text-sm leading-5 text-muted">Get the text from an app you already use, or connect a provider such as {provider.name}. A summary and to-dos can then be written from it.</AppText>}
          <View className="flex-row flex-wrap gap-2">
            {saved && <ActionButton icon={resume ? 'refresh' : 'document-text-outline'} isDisabled={disabled} onPress={confirm}
              label={resume ? `Resume with ${provider.name}` : entry ? `Retry with ${provider.name}` : `Transcribe with ${provider.name}`} />}
            {otherApp}
            {!saved && <ActionButton icon="settings-outline" label="Connect a provider" isDisabled={transcription.loading}
              onPress={() => router.push('/settings/provider')} />}
          </View>
        </>)}
      <OtherWays recording={recording} visible={choosing} onClose={() => setChoosing(false)} onDone={() => { setChoosing(false); open(); }} />
    </View>
  );
}
