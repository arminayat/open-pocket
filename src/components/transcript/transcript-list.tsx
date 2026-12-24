import { useCallback, useEffect, useEffectEvent, useMemo, useRef, useState } from 'react';
import { FlatList, View } from 'react-native';
import { useThemeColor } from 'heroui-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { ActionButton } from '@/components/action-button';
import { RecordingPlayer } from '@/components/recording-player';
import { AppText, TITLE_FONT, useSideMargins } from '@/components/screen';
import { useFixWord } from '@/components/use-fix-word';
import { usePlayback, usePlayer } from '@/contexts/player-context';
import { useTranscription } from '@/contexts/transcription-context';
import type { LocalRecording } from '@/lib/pocket/types';
import { changedWord } from '@/lib/transcription/corrections';
import {
  editLine, firstUnnamed, isUnchanged, knownSpeakers, lineAt, linesOf, renameSpeaker, speakerName, type TranscriptLine, type TranscriptText,
} from '@/lib/transcription/lines';
import type { TranscriptEntry } from '@/lib/transcription/state';
import { LineEditor } from './line-editor';
import { LineRow } from './line-row';
import { SpeakerEditor } from './speaker-editor';
import { useSpeakerColor } from './speakers';

const JUMP_TRIES = 12;
const CHANGED = 'This transcript changed while you were editing. Copy what you wrote, close this and open the line again.';

/** What was opened, in the transcript as it was then: another one may arrive from iCloud or a provider meanwhile. */
interface Opened { index: number; line: TranscriptLine; from: TranscriptText; count: number }

/** A transcript as lines to hear, correct and name, with the player underneath. */
export function TranscriptList({ recording, entry, title, details, openAt, onTranscribeAgain }: {
  recording: LocalRecording; entry: TranscriptEntry & { text: string }; title: string; details: string;
  /** The line to start at, for a search result. */
  openAt?: number;
  /** Offered when the transcript has no times, so lines can't be played. */
  onTranscribeAgain?: () => void;
}) {
  const transcription = useTranscription();
  const { playFrom, pause } = usePlayer();
  const playback = usePlayback();
  const { offer } = useFixWord();
  const color = useSpeakerColor();
  const insets = useSafeAreaInsets();
  const margins = useSideMargins(10);
  const playerMargins = useSideMargins(20);
  const background = useThemeColor('background');
  const list = useRef<FlatList>(null);
  const [editing, setEditing] = useState<Opened | null>(null);
  const [naming, setNaming] = useState<Opened & { speaker: number } | null>(null);
  const [saving, setSaving] = useState(false);
  /** Why the last try to save didn't work. */
  const [refused, setRefused] = useState<'changed' | 'unsaved' | null>(null);
  /** The list follows the voice until the person scrolls somewhere else. */
  const following = useRef(false);
  const tries = useRef(0);

  const lines = useMemo(() => linesOf(entry), [entry]);
  const speakerCount = useMemo(() => lines.reduce((highest, line) => Math.max(highest, line.speaker ?? -1), -1) + 1, [lines]);
  const unnamed = useMemo(() => firstUnnamed(lines, entry.speakers), [lines, entry.speakers]);
  const known = useMemo(() => knownSpeakers(Object.values(transcription.entries)), [transcription.entries]);
  const hasAudio = !recording.textOnly;
  const timed = useMemo(() => lines.some(line => line.start !== null), [lines]);
  const current = hasAudio && timed && (playback.playing || playback.currentTime > 0) ? lineAt(lines, playback.currentTime) : -1;

  const reveal = useCallback((index: number, animated: boolean) => {
    list.current?.scrollToIndex({ index, viewPosition: 0.35, animated });
  }, []);
  const follow = useEffectEvent((index: number) => { if (playback.playing && following.current && index >= 0) reveal(index, true); });
  useEffect(() => { follow(current); }, [current]);
  useEffect(() => {
    if (openAt === undefined || openAt <= 0) return;
    const timer = setTimeout(() => reveal(openAt, false), 0);
    return () => clearTimeout(timer);
  }, [openAt, reveal]);

  const hear = useCallback((index: number) => {
    const start = lines[index]?.start;
    if (!hasAudio || start == null) return;
    following.current = true;
    void playFrom(recording, start);
  }, [hasAudio, lines, playFrom, recording]);
  // Playback stops while a sheet is open, so the voice doesn't run on behind it.
  const open = useCallback((index: number): Opened => {
    pause();
    setRefused(null);
    return { index, line: lines[index], from: entry, count: speakerCount };
  }, [pause, lines, entry, speakerCount]);
  const openLine = useCallback((index: number) => { setEditing(open(index)); }, [open]);
  const openSpeaker = useCallback((speaker: number) => { setNaming({ ...open(sampleOf(lines, speaker)), speaker }); }, [open, lines]);

  /** Saves `next` unless `opened` isn't there any more the way the person saw it. */
  const save = async (opened: Opened, next: TranscriptText): Promise<boolean> => {
    if (!isUnchanged(opened.from, entry, opened.index)) { setRefused('changed'); return false; }
    setSaving(true);
    const saved = await transcription.setTranscript(recording, next);
    setSaving(false);
    setRefused(saved ? null : 'unsaved');
    return saved;
  };
  const saveLine = async (opened: Opened, text: string, speaker: string | number | null) => {
    if (!(await save(opened, editLine(entry, opened.index, text, speaker)))) return;
    const word = changedWord(opened.line.text, text);
    setEditing(null);
    // After the sheet is gone: iOS shows no alert on top of one that is closing.
    if (word) setTimeout(() => offer(word), 600);
  };
  const problem = refused === 'changed' ? CHANGED : refused ? transcription.error : null;
  const listenTo = ({ start, end }: TranscriptLine) => hasAudio && start !== null ? () => void playFrom(recording, start, end) : undefined;

  const hint = !hasAudio ? 'The audio was deleted. Hold a line to correct it.'
    : timed ? 'Tap a line to hear it. Hold it to correct it.' : 'Tap a line to correct it.';
  return (
    <View style={{ flex: 1, backgroundColor: background }}>
      <FlatList ref={list} data={lines} keyExtractor={(_, index) => String(index)} extraData={current}
        contentInsetAdjustmentBehavior="automatic" initialNumToRender={20} windowSize={11}
        contentContainerStyle={{ ...margins, paddingBottom: 32 }}
        onScrollBeginDrag={() => { following.current = false; }}
        onScrollToIndexFailed={({ index, averageItemLength }) => {
          // Lines differ in height, so the list gets close first and then finds the exact one.
          if (tries.current++ >= JUMP_TRIES) { tries.current = 0; return; }
          list.current?.scrollToOffset({ offset: averageItemLength * index, animated: false });
          setTimeout(() => reveal(index, false), 60);
        }}
        ListHeaderComponent={<View className="gap-2 px-3 pb-4">
          <AppText accessibilityRole="header" className="text-3xl" style={{ fontFamily: TITLE_FONT }}>{title}</AppText>
          <AppText className="text-xs text-muted">{details}</AppText>
          <AppText className="pt-1 text-sm leading-5 text-muted">{hint}</AppText>
          {hasAudio && !timed && onTranscribeAgain && <View className="items-start gap-2 pt-1">
            <AppText className="text-sm leading-5 text-muted">This transcript has no times. Transcribe it again to hear a line by tapping it.</AppText>
            <ActionButton icon="refresh" label="Transcribe again" onPress={onTranscribeAgain} />
          </View>}
          {transcription.error && <AppText className="text-sm text-danger" accessibilityRole="alert">{transcription.error}</AppText>}
        </View>}
        renderItem={({ item, index }) => {
          const turn = item.speaker !== null && (index === 0 || lines[index - 1].speaker !== item.speaker);
          return <LineRow index={index} line={item} timed={timed} playing={index === current}
            name={turn ? speakerName(entry.speakers, item.speaker!) : null} color={turn ? color(item.speaker!) : undefined} asks={unnamed.has(index)}
            onPlay={hear} onEdit={openLine} onSpeaker={openSpeaker} />;
        }} />
      {hasAudio && <View className="border-t border-separator pt-3" style={{ backgroundColor: background, paddingBottom: Math.max(insets.bottom, 12), ...playerMargins }}>
        <RecordingPlayer recording={recording} compact />
      </View>}
      {editing && <LineEditor key={editing.index} line={editing.line} speakers={editing.from.speakers} count={editing.count} saving={saving}
        problem={problem} onListen={listenTo(editing.line)} onCancel={() => setEditing(null)}
        onSave={(text, speaker) => void saveLine(editing, text, speaker)} />}
      {naming && <SpeakerEditor key={naming.speaker} speaker={naming.speaker} speakers={naming.from.speakers} known={known} saving={saving}
        problem={problem} sample={naming.line.text} onListen={listenTo(naming.line)} onCancel={() => setNaming(null)}
        onSave={name => void save(naming, renameSpeaker(entry, naming.speaker, name)).then(saved => { if (saved) setNaming(null); })} />}
    </View>
  );
}

/** Something a speaker said that is long enough to recognise them by. */
function sampleOf(lines: TranscriptLine[], speaker: number): number {
  return lines.reduce((best, line, index) => line.speaker === speaker
    && (best < 0 || (line.text.length > lines[best].text.length && lines[best].text.length < 80)) ? index : best, -1);
}
