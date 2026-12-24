import { View } from 'react-native';
import Constants from 'expo-constants';
import { Stack, useRouter } from 'expo-router';
import { ListGroup, Separator, Switch } from 'heroui-native';
import { Button } from '@/components/button';
import { useAppTheme } from '@/contexts/app-theme-context';
import { usePocket } from '@/contexts/pocket-context';
import { Icon } from '@/components/icon';
import { Screen } from '@/components/screen';
import { AiRow } from '@/components/ai-settings';
import { ExportRow } from '@/components/export/export-settings';
import { ICloudIssues, ICloudRow } from '@/components/icloud-settings';
import { LearnMore } from '@/components/learn-more';
import { RecorderSection } from '@/components/recorder-section';
import { Section } from '@/components/settings-parts';
import { SheetLead, SheetPoint } from '@/components/sheet';
import { TranscriptionRow } from '@/components/transcription-settings';
import { recorderService } from '../../../../modules/pocket-recorder';

function AutoDownloadRow() {
  const { settings, changeSettings } = usePocket();
  return (
    <ListGroup.Item accessible={false}>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Get new recordings</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>{!settings.autoDownload ? 'Off' : recorderService ? 'Also while Open Pocket is closed' : 'While Open Pocket is open'}</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix className="flex-row items-center gap-3">
        <LearnMore title="Get new recordings" icon>
          <SheetLead>New recordings save to this iPhone on their own, over Bluetooth.</SheetLead>
          <View className="gap-3 pt-1">
            <SheetPoint icon="walk-outline">Your Pocket only has to be near your iPhone. What you recorded elsewhere arrives when they meet again.</SheetPoint>
            <SheetPoint icon="moon-outline">Open Pocket doesn’t have to be open, and the iPhone can stay locked.</SheetPoint>
            <SheetPoint icon="close-circle-outline">Only when you swipe Open Pocket away in the app switcher does iOS keep it from working. Then recordings arrive when you open it again.</SheetPoint>
          </View>
        </LearnMore>
        <Switch isSelected={settings.autoDownload} onSelectedChange={autoDownload => changeSettings({ autoDownload })}
          accessibilityLabel="Get new recordings" />
      </ListGroup.ItemSuffix>
    </ListGroup.Item>
  );
}

/** The recorder talks to one device at a time, so an iPhone that stays connected would keep a Mac away from it. */
function ShareRow() {
  const { settings, changeSettings, mac } = usePocket();
  const isShared = settings.sharesPocket ?? Boolean(mac);
  return (
    <ListGroup.Item accessible={false}>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Share Pocket with my Mac</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>{isShared ? 'Looks for new recordings about every 15 minutes, then lets go' : 'Off. New recordings arrive at once'}</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix>
        <Switch isSelected={isShared} onSelectedChange={sharesPocket => changeSettings({ sharesPocket })} accessibilityLabel="Share Pocket with my Mac" />
      </ListGroup.ItemSuffix>
    </ListGroup.Item>
  );
}

const version = Constants.expoConfig?.version ?? '0.1.0';
const build = Constants.expoConfig?.ios?.buildNumber;
/** Shown under the last section, like the Mac app's Settings footer. */
const ABOUT = `Open Pocket ${version}${build ? ` (${build})` : ''} · unofficial, not affiliated with the maker of Pocket`;

/** Diagnostics live on their own page, reached from the bottom of Settings. */
function DebugRow() {
  const router = useRouter();
  return (
    <ListGroup.Item accessibilityRole="button" onPress={() => router.push('/settings/debug')}>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Debug</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>Connection log and diagnostic report</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix />
    </ListGroup.Item>
  );
}

export default function SettingsScreen() {
  const { isDark, toggleTheme } = useAppTheme();
  const { settings, saved } = usePocket();
  return (
    <Screen>
      <Stack.Screen options={{
        headerRight: () => <Button isIconOnly variant="ghost" accessibilityLabel="Switch color theme" onPress={toggleTheme}>
          <Icon name={isDark ? 'sunny-outline' : 'moon-outline'} size={22} color={isDark ? '#fafafa' : '#18181b'} />
        </Button>,
      }} />
      <RecorderSection />
      <Section title="Recordings">
        <ListGroup>
          <AutoDownloadRow />
          <Separator className="mx-4" />
          {recorderService && settings.autoDownload && saved && <><ShareRow /><Separator className="mx-4" /></>}
          <ICloudRow />
        </ListGroup>
        <ICloudIssues />
      </Section>
      <Section title="Transcripts">
        <ListGroup>
          <TranscriptionRow />
          <Separator className="mx-4" />
          <AiRow />
          <Separator className="mx-4" />
          <ExportRow />
        </ListGroup>
      </Section>
      <Section title="Troubleshooting" footer={ABOUT}>
        <ListGroup>
          <DebugRow />
        </ListGroup>
      </Section>
    </Screen>
  );
}
