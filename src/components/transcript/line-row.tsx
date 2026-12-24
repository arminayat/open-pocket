import { memo } from 'react';
import { Pressable, View } from 'react-native';
import { AppText } from '@/components/screen';
import { clock, type TranscriptLine } from '@/lib/transcription/lines';

interface Props {
  index: number;
  line: TranscriptLine;
  /** The speaker's name when a new turn starts here. */
  name: string | null;
  color?: string;
  /** Asks who it is, where a speaker without a name speaks first. */
  asks: boolean;
  timed: boolean;
  playing: boolean;
  onPlay(index: number): void;
  onEdit(index: number): void;
  onSpeaker(speaker: number): void;
}

/** One line: a tap plays it, a long press opens it for correction, and a tap on the name says who that is. */
export const LineRow = memo(function LineRow({ index, line, name, color, asks, timed, playing, onPlay, onEdit, onSpeaker }: Props) {
  const playable = line.start !== null;
  return (
    <View className={name && index ? 'pt-3' : ''}>
      {name && <Pressable accessibilityRole="button" accessibilityHint="Says who this is" hitSlop={8}
        className={`flex-row items-baseline gap-2 self-start pb-0.5 active:opacity-50 ${timed ? 'ml-[60px]' : 'ml-3'}`} onPress={() => onSpeaker(line.speaker!)}>
        <AppText className="text-sm" style={{ color, fontFamily: 'Inter_600SemiBold' }}>{name}</AppText>
        {asks && <AppText className="text-xs text-muted">Who is this?</AppText>}
      </Pressable>}
      <Pressable accessibilityRole="button" accessibilityState={{ selected: playing }}
        accessibilityLabel={`${line.start === null ? '' : `${clock(line.start)}, `}${line.text}`}
        accessibilityHint={playable ? 'Plays from here' : undefined}
        accessibilityActions={[{ name: 'edit', label: 'Edit line' }]} onAccessibilityAction={() => onEdit(index)}
        onPress={() => (playable ? onPlay(index) : onEdit(index))} onLongPress={() => onEdit(index)} delayLongPress={350}
        className={`flex-row gap-3 rounded-xl px-3 py-1.5 active:bg-default ${playing ? 'bg-accent-soft' : ''}`}>
        {timed && <AppText className="w-9 pt-1 text-right text-xs text-muted" numberOfLines={1} adjustsFontSizeToFit style={{ fontVariant: ['tabular-nums'] }}>
          {line.start === null ? '' : clock(line.start)}</AppText>}
        <AppText className="flex-1 text-base leading-6">{line.text}</AppText>
      </Pressable>
    </View>
  );
});
