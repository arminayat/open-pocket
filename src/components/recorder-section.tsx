import { useEffect, useRef } from 'react';
import { ActionSheetIOS, Alert, findNodeHandle, View } from 'react-native';
import { useRouter } from 'expo-router';
import { Card, Chip, ListGroup, Separator } from 'heroui-native';
import { Button } from '@/components/button';
import { Icon } from './icon';
import { usePocket } from '@/contexts/pocket-context';
import { useAppTheme } from '@/contexts/app-theme-context';
import { AppText } from '@/components/screen';
import { PocketDevice } from '@/components/pocket-device';
import { recorderColor } from '@/lib/pocket/protocol';
import { Section } from '@/components/settings-parts';
import { SetupSteps } from '@/components/setup-steps';
import { MacKeyRow } from '@/components/mac-key';
import { StartAnywhereRow } from '@/components/start-anywhere';
import { StillRecordingRow } from '@/components/still-recording';
import { recorderService } from '../../modules/pocket-recorder';

type ChipColor = 'accent' | 'default' | 'success' | 'danger';

/** Recorder work in progress is shown on the card's chip instead of a separate status line. */
const ACTIVE_STATUS: Record<string, [label: string, color: ChipColor]> = {
  connect: ['Connecting…', 'accent'],
  listing: ['Checking recordings…', 'accent'],
  sync: ['Saving recordings…', 'accent'],
  download: ['Downloading…', 'accent'],
  starting: ['Starting…', 'accent'],
  stopping: ['Stopping…', 'accent'],
  delete: ['Deleting…', 'accent'],
  disconnect: ['Disconnecting…', 'default'],
  forget: ['Forgetting…', 'default'],
};

/** Rare recorder actions stay out of the way behind the card's ⋯. */
function RecorderMenu() {
  const pocket = usePocket();
  const { isDark } = useAppTheme();
  const button = useRef<View>(null);
  const connected = Boolean(pocket.device);
  const forget = () => Alert.alert('Forget this recorder?', 'Open Pocket can’t connect to it until you set it up again. Your recordings stay on this iPhone.', [
    { text: 'Cancel', style: 'cancel' },
    { text: 'Forget', style: 'destructive', onPress: () => void pocket.forget() },
  ]);
  // iOS's own sheet: VoiceOver doesn't find the items of HeroUI's menu.
  const choose = () => ActionSheetIOS.showActionSheetWithOptions({
    options: [connected ? 'Disconnect' : 'Reconnect', 'Forget this recorder…', 'Cancel'], destructiveButtonIndex: 1, cancelButtonIndex: 2,
    anchor: findNodeHandle(button.current) ?? undefined,
  }, index => {
    if (index === 0) void (connected ? pocket.disconnect() : pocket.reconnect());
    if (index === 1) forget();
  });
  return (
    <Button ref={button} isIconOnly size="sm" variant="ghost" className="-my-2 -mr-2" isDisabled={Boolean(pocket.busy)}
      accessibilityLabel="Recorder options" onPress={choose}>
      <Icon name="ellipsis-horizontal" size={20} color={isDark ? '#a1a1aa' : '#71717a'} />
    </Button>
  );
}

function RecorderCard() {
  const pocket = usePocket();
  const connected = Boolean(pocket.device);
  const name = pocket.device?.name || pocket.saved?.device.name;
  const [status, color]: [string, ChipColor] = (pocket.busy && ACTIVE_STATUS[pocket.busy]) || (pocket.recording && ['Recording', 'danger'])
    || (connected ? ['Connected', 'success'] : ['Not connected', 'default']);
  return (
    <Card>
      <Card.Body className="flex-row gap-5">
        <PocketDevice connected={connected} recording={Boolean(pocket.recording)} color={recorderColor(name)} width={84} />
        <View className="flex-1 self-stretch justify-between gap-4 py-1">
          <View className="gap-1.5">
            <View className="flex-row items-center justify-between">
              <View accessibilityLiveRegion="polite"><Chip size="sm" variant="soft" color={color}>{status}</Chip></View>
              <RecorderMenu />
            </View>
            <Card.Title numberOfLines={1}>{name || 'Pocket recorder'}</Card.Title>
          </View>
          <AppText className="text-sm text-muted">
            {pocket.info ? `${pocket.info.battery === null ? '—' : `${pocket.info.battery}%`} battery · v${pocket.info.firmware}` : 'Keep your Pocket near your iPhone.'}
          </AppText>
        </View>
      </Card.Body>
    </Card>
  );
}

/** The recorder at the top of Settings: its card once set up, otherwise the setup steps. */
export function RecorderSection() {
  const pocket = usePocket();
  const router = useRouter();
  const loading = pocket.busy === 'loading';
  const setupComplete = Boolean(pocket.saved);
  // Once the Pocket accepts the key, its recordings are what everyone wants to see.
  const wasMissing = useRef(false);
  useEffect(() => {
    if (setupComplete && wasMissing.current) router.navigate('/(tabs)/recordings');
    wasMissing.current = !loading && !setupComplete;
  }, [loading, setupComplete, router]);
  return (
    <Section title={setupComplete ? 'Recorder' : 'Set up your Pocket'}
      footer={setupComplete ? undefined : 'Your Pocket has to be set up in the official Pocket app first.'}>
      {!loading && (setupComplete ? <>
        <RecorderCard />
        <ListGroup>
          {recorderService && <>
            <StartAnywhereRow />
            <Separator className="mx-4" />
            <StillRecordingRow />
            <Separator className="mx-4" />
          </>}
          <MacKeyRow />
        </ListGroup>
      </> : <SetupSteps />)}
    </Section>
  );
}
