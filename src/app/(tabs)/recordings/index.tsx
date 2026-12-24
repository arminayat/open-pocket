import { useDeferredValue, useMemo, useState } from 'react';
import { FlatList, View } from 'react-native';
import { Stack, useRouter } from 'expo-router';
import { Card, ListGroup, Spinner, useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { Icon } from '@/components/icon';
import { RecorderBar } from '@/components/recordings/recorder-bar';
import { DaySection, RecordingRow } from '@/components/recordings/recording-row';
import { closeOpenRow } from '@/components/recordings/swipe-to-delete';
import { byDay, useRecordings, type RecordingDay, type RecordingItem } from '@/components/recordings/use-recordings';
import { AppText, useSideMargins } from '@/components/screen';
import { usePocket } from '@/contexts/pocket-context';
import { createSearch, excerpt, type SearchHit } from '@/lib/search';

type Row = RecordingDay | { hit: SearchHit; item: RecordingItem };

const count = (items: number, one: string, many: string) => items === 1 ? `1 ${one}` : `${items} ${many}`;

export default function RecordingsScreen() {
  const pocket = usePocket();
  const router = useRouter();
  const [background, foreground, muted] = useThemeColor(['background', 'foreground', 'muted']);
  const margins = useSideMargins();
  const { shown, clutter } = useRecordings();
  const [typed, setTyped] = useState('');
  // Typing stays quick however much there is to look through.
  const query = useDeferredValue(typed.trim());
  const [search] = useState(createSearch);
  const rows = useMemo<Row[]>(() => {
    if (!query) return byDay(shown);
    const items = new Map([...shown, ...clutter].map(item => [item.recording.id, item]));
    return search([...items.values()].map(item => item.text), query).map(hit => ({ hit, item: items.get(hit.id)! }));
  }, [query, shown, clutter, search]);
  const empty = !shown.length && !clutter.length;
  const setupNeeded = pocket.busy !== 'loading' && !pocket.saved && empty;
  /** The first look at a Pocket takes a while, and until then nobody knows whether it has recordings. */
  const isLooking = Boolean(pocket.device) && (pocket.busy === 'connect' || pocket.busy === 'listing');
  /** Words can only be found where there is text. */
  const silent = query ? shown.filter(item => item.transcript === undefined).length : 0;

  const header = query ? <AppText className="text-sm leading-5 text-muted" accessibilityLiveRegion="polite">{rows.length
    ? count(rows.length, 'recording', 'recordings') : `Nothing found for “${query}”.`}</AppText> : <>
    {pocket.saved && <RecorderBar />}
    {/* A first launch with nothing saved: lead straight to the setup steps in Settings. */}
    {setupNeeded ? <Card><Card.Body className="gap-3">
      <Card.Title>Set up your Pocket</Card.Title>
      <Card.Description>Connect your recorder once, and new recordings save to this iPhone on their own.</Card.Description>
      <Button variant="primary" onPress={() => router.navigate('/(tabs)/settings')}>Set up Pocket</Button>
    </Card.Body></Card>
      : empty && (isLooking ? <Card><Card.Body className="flex-row items-center gap-3" accessibilityLiveRegion="polite">
        <Spinner size="sm" /><Card.Description className="flex-1">Looking for recordings on your Pocket…</Card.Description>
      </Card.Body></Card>
        : <Card><Card.Body className="gap-2"><Card.Title>No recordings yet</Card.Title><Card.Description>Press the button on your Pocket or tap Record. The recording appears here.</Card.Description></Card.Body></Card>)}
  </>;
  const footer = query ? silent > 0 && <AppText className="text-xs leading-5 text-muted">{
    `${count(silent, 'recording has', 'recordings have')} no transcript yet, so what was said in ${silent === 1 ? 'it' : 'them'} can’t be found.`}</AppText>
    : clutter.length > 0 && <ListGroup>
      <ListGroup.Item accessibilityRole="button" onPress={() => router.push('/recordings/short')}>
        <ListGroup.ItemPrefix><Icon name="file-tray-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
        <ListGroup.ItemContent>
          <ListGroup.ItemTitle>Short and empty</ListGroup.ItemTitle>
          <ListGroup.ItemDescription>{count(clutter.length, 'recording', 'recordings')} kept out of the way</ListGroup.ItemDescription>
        </ListGroup.ItemContent>
        <ListGroup.ItemSuffix />
      </ListGroup.Item>
    </ListGroup>;
  return <>
    <Stack.Screen options={{
      headerRight: () => pocket.device && (pocket.busy === 'listing' ? <Spinner size="sm" />
        : <Button isIconOnly variant="ghost" isDisabled={Boolean(pocket.busy)} accessibilityLabel="Refresh recordings" onPress={() => void pocket.refresh()}>
          <Icon name="refresh" size={22} color={foreground} />
        </Button>),
    }} />
    {!empty && <Stack.SearchBar placeholder="Titles, words and names" autoCapitalize="none" hideWhenScrolling={false}
      onChangeText={event => setTyped(event.nativeEvent.text)} onCancelButtonPress={() => setTyped('')} />}
    {/* Results are a list of their own, so they start at the top. `automaticallyAdjustKeyboardInsets` would move them behind
        the header with every key press; dragging closes the keyboard instead. */}
    <FlatList<Row> key={query ? 'found' : 'days'} data={rows} keyExtractor={row => 'hit' in row ? row.hit.id : row.day} style={{ flex: 1, backgroundColor: background }}
      contentInsetAdjustmentBehavior="automatic" onScrollBeginDrag={closeOpenRow} keyboardDismissMode="on-drag" keyboardShouldPersistTaps="handled"
      contentContainerStyle={{ paddingBottom: 40, ...margins, gap: query ? 10 : 18 }} initialNumToRender={6}
      ListHeaderComponent={<View className="gap-[18px]">{header}</View>} ListFooterComponent={footer ? <View className="pt-1">{footer}</View> : null}
      renderItem={({ item: row }) => 'hit' in row
        ? <ListGroup className="overflow-hidden"><RecordingRow item={row.item} found={{ place: row.hit.place, excerpt: excerpt(row.hit.text, query) }} /></ListGroup>
        : <DaySection day={row.day} items={row.items} />} />
  </>;
}
