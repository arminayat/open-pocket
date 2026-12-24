import { FlatList, View } from 'react-native';
import { Stack, useRouter } from 'expo-router';
import { useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { DaySection } from '@/components/recordings/recording-row';
import { closeOpenRow } from '@/components/recordings/swipe-to-delete';
import { byDay, useRecordings } from '@/components/recordings/use-recordings';
import { AppText, useSideMargins } from '@/components/screen';
import { useDeleteRecordings } from '@/components/use-delete-recordings';

/** Accidental presses, silence and dictations: out of the way, but never gone without being asked. */
export default function ShortRecordingsScreen() {
  const margins = useSideMargins();
  const { clutter } = useRecordings();
  const router = useRouter();
  const remove = useDeleteRecordings();
  const background = useThemeColor('background');
  return <>
    <Stack.Screen options={{ title: 'Short and empty' }} />
    <FlatList data={byDay(clutter)} keyExtractor={day => day.day} style={{ flex: 1, backgroundColor: background }} contentInsetAdjustmentBehavior="automatic" onScrollBeginDrag={closeOpenRow}
      contentContainerStyle={{ paddingBottom: 40, ...margins, gap: 18 }}
      ListHeaderComponent={<View className="gap-4">
        <AppText className="text-sm leading-5 text-muted">{clutter.length
          ? 'Under 4 seconds, without a word, or made while Pocket was your Mac’s microphone. They are not transcribed or summarized automatically.'
          : 'Nothing here. Accidental presses and recordings without a word are put here, out of your way.'}</AppText>
        {clutter.length > 0 && <Button variant="danger-soft" onPress={() => remove(clutter.map(item => item.recording), () => router.back())}>
          {clutter.length === 1 ? 'Delete it' : `Delete all ${clutter.length}`}</Button>}
      </View>}
      renderItem={({ item }) => <DaySection {...item} />} />
  </>;
}
