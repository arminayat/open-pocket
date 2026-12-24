import { useState } from 'react';
import { Alert, View } from 'react-native';
import { useRouter } from 'expo-router';
import { Card, ListGroup, Separator, Spinner, Switch, useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { Icon } from '@/components/icon';
import { AppText } from '@/components/screen';
import { ChoiceList, ErrorRow, Section } from '@/components/settings-parts';
import { Sheet } from '@/components/sheet';
import { useExport } from '@/contexts/export-context';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import { requireExportNative, type ReminderList } from '../../../modules/pocket-export';
import { allowReminders } from './use-reminders';

const count = (notes: number) => notes === 1 ? '1 note' : `${notes} notes`;

/** `Vault › Open Pocket`: notes get a folder of their own in an Obsidian vault. */
const place = (folder: { name: string; vault: boolean }) => folder.vault ? `${folder.name} › Open Pocket` : folder.name;

function useStatus(): string {
  const { progress, waiting, count: notes } = useExport();
  if (progress) return `Writing ${Math.min(progress.done + 1, progress.total)} of ${progress.total}…`;
  if (waiting) return `${count(notes)} · ${waiting} waiting for iCloud`;
  return notes ? `${count(notes)} · Up to date` : 'New recordings with text appear here';
}

function FolderSection() {
  const exporting = useExport();
  const { folder, audio, progress } = exporting;
  const status = useStatus();
  const [muted, danger] = useThemeColor(['muted', 'danger']);
  if (!folder) {
    return (
      <Section title="Obsidian or any folder" footer="For Obsidian, tap Browse and open your vault: On My iPhone › Obsidian, or iCloud Drive › Obsidian.">
        <Card><Card.Body className="gap-4">
          <View className="gap-1">
            <Card.Title>Every recording as a note</Card.Title>
            <Card.Description>The summary, to-dos, your notes and the transcript in one Markdown file. New recordings appear by themselves.</Card.Description>
          </View>
          <Button isDisabled={exporting.loading} onPress={() => void exporting.chooseFolder()}>Choose a folder</Button>
        </Card.Body></Card>
      </Section>
    );
  }
  const stop = () => Alert.alert(`Stop exporting to “${folder.name}”?`, 'The notes that are already there stay.', [
    { text: 'Cancel', style: 'cancel' }, { text: 'Stop exporting', style: 'destructive', onPress: () => void exporting.stop() }]);
  return (
    <Section title="Obsidian or any folder" footer="Notes you edit, move or delete stay the way you left them.">
      <ListGroup>
        <ListGroup.Item accessible={false}>
          <ListGroup.ItemPrefix><Icon name="folder-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>{place(folder)}</ListGroup.ItemTitle>
            <ListGroup.ItemDescription accessibilityLiveRegion="polite">{status}</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix>{progress ? <Spinner size="sm" />
            : <Button size="sm" variant="ghost" className="-mr-3" onPress={() => void exporting.chooseFolder()}>Change</Button>}</ListGroup.ItemSuffix>
        </ListGroup.Item>
        <Separator className="mx-4" />
        <ListGroup.Item accessible={false}>
          <ListGroup.ItemPrefix><Icon name="musical-notes-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>Include the audio</ListGroup.ItemTitle>
            <ListGroup.ItemDescription>Copies each MP3 next to its note</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix>
            <Switch accessibilityLabel="Include the audio" isSelected={audio} isDisabled={Boolean(progress)} onSelectedChange={value => void exporting.setAudio(value)} />
          </ListGroup.ItemSuffix>
        </ListGroup.Item>
        <Separator className="mx-4" />
        <ListGroup.Item accessibilityRole="button" onPress={stop}>
          <ListGroup.ItemPrefix><Icon name="close-circle-outline" size={20} color={danger} /></ListGroup.ItemPrefix>
          <ListGroup.ItemContent><ListGroup.ItemTitle className="text-danger">Stop exporting</ListGroup.ItemTitle></ListGroup.ItemContent>
          <ListGroup.ItemSuffix><View /></ListGroup.ItemSuffix>
        </ListGroup.Item>
      </ListGroup>
    </Section>
  );
}

function RemindersSection() {
  const { autoReminders, list, setAutoReminders, setList, loading } = useExport();
  const [lists, setLists] = useState<ReminderList[] | null>(null);
  const change = async (enabled: boolean) => { if (!enabled || await allowReminders()) await setAutoReminders(enabled); };
  const choose = async () => {
    try { if (await allowReminders()) setLists(await requireExportNative().reminderLists()); }
    catch (cause) { diagnostics.log('export', `Reading the lists of Reminders: ${safeErrorMessage(cause)}`); }
  };
  const standard = lists?.find(item => item.isDefault);
  return (
    <Section title="Apple Reminders" footer="To-dos come from the summaries. You can also add single ones on a recording’s page.">
      <ListGroup>
        <ListGroup.Item accessible={false}>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>Add to-dos automatically</ListGroup.ItemTitle>
            <ListGroup.ItemDescription>{autoReminders ? 'From every new summary, with the day when one was said' : 'Off'}</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix>
            <Switch accessibilityLabel="Add to-dos to Reminders automatically" isSelected={autoReminders} isDisabled={loading} onSelectedChange={value => void change(value)} />
          </ListGroup.ItemSuffix>
        </ListGroup.Item>
        <Separator className="mx-4" />
        <ListGroup.Item accessibilityRole="button" onPress={() => void choose()}>
          <ListGroup.ItemContent>
            <ListGroup.ItemTitle>Reminders list</ListGroup.ItemTitle>
            <ListGroup.ItemDescription>{list?.title ?? 'Default list'}</ListGroup.ItemDescription>
          </ListGroup.ItemContent>
          <ListGroup.ItemSuffix />
        </ListGroup.Item>
      </ListGroup>
      <Sheet title="Where to-dos go" visible={lists !== null} onClose={() => setLists(null)} scrollable={(lists?.length ?? 0) > 6}>
        <ChoiceList label="lists" selected={lists?.some(item => item.id === list?.id) ? list!.id : ''}
          items={[{ id: '', title: 'Default list', description: `${standard ? `Now “${standard.title}”. ` : ''}You choose it in your iPhone’s Settings, under Reminders.` },
            ...(lists ?? []).map(item => ({ id: item.id, title: item.title }))]}
          onSelect={id => { const found = lists?.find(item => item.id === id); void setList(found ? { id, title: found.title } : null); setLists(null); }} />
      </Sheet>
    </Section>
  );
}

/** The Settings row; folder and Reminders live on their own page. */
export function ExportRow() {
  const { folder, autoReminders, error, progress } = useExport();
  const router = useRouter();
  const places = [...(folder ? [folder.name] : []), ...(autoReminders ? ['Reminders'] : [])];
  return (
    <ListGroup.Item accessibilityRole="button" onPress={() => router.push('/settings/export')}>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Export</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>{error ? 'Needs attention' : progress ? 'Writing notes…' : places.length ? places.join(' · ') : 'Obsidian, folders and Reminders'}</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix />
    </ListGroup.Item>
  );
}

/** The Export page: a folder for Markdown notes, and to-dos in Apple Reminders. */
export function ExportSettings() {
  const { error, clearError, loading } = useExport();
  return (
    <View className="gap-6">
      {error && <ErrorRow message={error} onDismiss={clearError} />}
      {loading && <View className="flex-row items-center gap-2" accessibilityState={{ busy: true }}><Spinner size="sm" /><AppText className="text-sm text-muted">Loading…</AppText></View>}
      <FolderSection />
      <RemindersSection />
    </View>
  );
}
