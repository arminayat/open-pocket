import { View } from 'react-native';
import { useRouter } from 'expo-router';
import { ListGroup, Separator, Spinner, useThemeColor } from 'heroui-native';
import { Icon } from '@/components/icon';
import { AppText, useLargeText } from '@/components/screen';
import { Section } from '@/components/settings-parts';
import { useDeleteRecordings } from '@/components/use-delete-recordings';
import { usePocket } from '@/contexts/pocket-context';
import { formatDuration, recordingDay, recordingTime } from '@/lib/pocket/recording-list';
import type { Excerpt, Place } from '@/lib/search';
import { SwipeToDelete } from './swipe-to-delete';
import type { RecordingDay, RecordingItem } from './use-recordings';

const PLACE_NAMES: Record<Place, string> = { title: '', speakers: 'Speakers', summary: 'Summary', notes: 'Notes', transcript: 'Transcript' };

/** One recording: its title or time, where it is, and for a search what was found. */
export function RecordingRow({ item, found }: { item: RecordingItem; found?: { place: Place; excerpt: Excerpt | null } }) {
  const { progress } = usePocket();
  const router = useRouter();
  const remove = useDeleteRecordings();
  const largeText = useLargeText();
  const [muted, surface] = useThemeColor(['muted', 'surface']);
  const { recording, local } = item;
  // Without a title, the first words tell recordings apart better than a time does.
  const title = item.title ?? (item.transcript ? `“${item.transcript.split('\n', 1)[0]}”` : undefined);
  const downloading = progress?.recordingId === recording.id;
  const time = recordingTime(recording);
  const duration = formatDuration(recording.durationSeconds);
  // Nothing to say about the usual case: it's on this iPhone.
  const state = downloading ? 'saving' : local?.textOnly ? 'text only' : local ? '' : 'still on your Pocket';
  const details = [...(found ? [recordingDay(recording)] : []), ...(title || found ? [time] : []), duration].join(' · ');
  // What was said opens where it was said; everything else is on the recording's page.
  const open = () => router.push(found?.place === 'transcript' && found.excerpt
    ? { pathname: '/recordings/transcript', params: { id: recording.id, line: String(found.excerpt.line) } }
    : { pathname: '/recordings/[id]', params: { id: recording.id } });
  const excerpt = found && found.place !== 'title' ? found.excerpt : null;
  return (
    <SwipeToDelete onDelete={() => remove([recording])}>
      <ListGroup.Item accessibilityRole="button" accessibilityLabel={`${title ? `${title}, ` : ''}${time}, ${duration}${state && `, ${state}`}${
        excerpt ? `, ${PLACE_NAMES[found!.place]}: ${excerpt.before}${excerpt.match}${excerpt.after}` : ''}`}
        accessibilityActions={[{ name: 'delete', label: 'Delete' }]} onAccessibilityAction={() => remove([recording])}
        style={{ backgroundColor: surface }} onPress={open}>
        <ListGroup.ItemContent>
          <ListGroup.ItemTitle numberOfLines={largeText ? 3 : 1}>{title ?? time}</ListGroup.ItemTitle>
          <ListGroup.ItemDescription>{details}</ListGroup.ItemDescription>
          {excerpt && <AppText className="pt-1 text-sm leading-5 text-muted" numberOfLines={3}>
            {`${PLACE_NAMES[found!.place]}: ${excerpt.before}`}
            <AppText className="text-sm text-foreground" style={{ fontFamily: 'Inter_600SemiBold' }}>{excerpt.match}</AppText>
            {excerpt.after}
          </AppText>}
        </ListGroup.ItemContent>
        <ListGroup.ItemSuffix className="flex-row items-center gap-2">
          {downloading ? <Spinner size="sm" />
            : Boolean(state) && <Icon name={local ? 'document-text-outline' : 'cloud-download-outline'} size={18} color={muted} />}
          <Icon name="chevron-forward" size={16} color={muted} />
        </ListGroup.ItemSuffix>
      </ListGroup.Item>
    </SwipeToDelete>
  );
}

/** The recordings of one day under its name. */
export function DaySection({ day, items }: RecordingDay) {
  return (
    <Section title={day}>
      <ListGroup className="overflow-hidden">
        {items.map((item, index) => <View key={item.recording.id}>
          {index > 0 && <Separator className="mx-4" />}
          <RecordingRow item={item} />
        </View>)}
      </ListGroup>
    </Section>
  );
}
