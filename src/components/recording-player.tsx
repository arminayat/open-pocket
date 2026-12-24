import { useEffect, useState } from 'react';
import { View } from 'react-native';
import { Slider, useThemeColor } from 'heroui-native';
import { MaterialIcons } from '@expo/vector-icons';
import { Button } from '@/components/button';
import { usePlayback, usePlayer } from '@/contexts/player-context';
import type { LocalRecording } from '@/lib/pocket/types';
import { clock } from '@/lib/transcription/lines';
import { Icon } from './icon';
import { AppText } from './screen';

const SKIP_SECONDS = 5;

/** Transport for a recording: draggable position, 5-second skips and play/pause; `compact` is one row for a bottom bar. */
export function RecordingPlayer({ recording, compact = false }: { recording: LocalRecording; compact?: boolean }) {
  const { open, play, seek, player, error } = usePlayer();
  const status = usePlayback();
  const [foreground, background] = useThemeColor(['foreground', 'background']);
  /** Position under the finger while dragging; playback position otherwise. */
  const [scrub, setScrub] = useState<number | null>(null);
  useEffect(() => open(recording.uri), [open, recording.uri]);
  const duration = status.duration > 0 ? status.duration : recording.durationSeconds;
  const position = Math.min(duration, scrub ?? status.currentTime);
  const move = (seconds: number) => void seek(Math.min(duration, seconds));
  const toggle = async () => {
    if (status.playing) { player.pause(); return; }
    if (status.didJustFinish || status.currentTime >= duration - 0.05) await seek(0);
    await play();
  };
  const failed = error ?? (status.playbackState === 'failed' ? 'This recording could not be loaded.' : null);

  const slider = (
    <Slider value={position} minValue={0} maxValue={Math.max(duration, 0.1)} step={0.1} isDisabled={!status.isLoaded}
      aria-label="Playback position" onChange={value => setScrub(value as number)}
      onChangeEnd={value => { setScrub(null); move(value as number); }}>
      <Slider.Track>
        <Slider.Fill />
        <Slider.Thumb />
      </Slider.Track>
    </Slider>
  );
  const skip = (seconds: number) => (
    <Button isIconOnly variant="ghost" isDisabled={!status.isLoaded} accessibilityLabel={`${seconds < 0 ? 'Back' : 'Forward'} ${SKIP_SECONDS} seconds`}
      onPress={() => move(status.currentTime + seconds)}>
      <MaterialIcons name={seconds < 0 ? 'replay-5' : 'forward-5'} size={24} color={foreground} />
    </Button>
  );
  const playButton = (
    <Button isIconOnly className={`${compact ? 'h-11 w-11' : 'h-12 w-12'} rounded-full bg-foreground`} isDisabled={!status.isLoaded}
      accessibilityLabel={status.playing ? 'Pause' : 'Play'} onPress={() => void toggle()}>
      <Icon name={status.playing ? 'pause' : 'play'} size={compact ? 20 : 22} color={background} style={status.playing ? undefined : { marginLeft: 2 }} />
    </Button>
  );
  const times = (
    <View className="flex-row justify-between">
      <AppText className="text-xs text-muted">{clock(position)}</AppText>
      <AppText className="text-xs text-muted">-{clock(Math.max(0, duration - position))}</AppText>
    </View>
  );
  return (
    <View className="gap-1">
      {compact ? <View className="flex-row items-center gap-2">
        {playButton}
        <View className="flex-1 gap-1">{slider}{times}</View>
        <View className="-mr-2">{skip(-SKIP_SECONDS)}</View>
      </View> : <>
        <View className="gap-1">{slider}{times}</View>
        <View className="flex-row items-center justify-center gap-6">{skip(-SKIP_SECONDS)}{playButton}{skip(SKIP_SECONDS)}</View>
      </>}
      {failed && <AppText className="text-xs text-danger" accessibilityRole="alert">{failed}</AppText>}
    </View>
  );
}
