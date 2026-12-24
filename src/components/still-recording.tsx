import { useEffect, useEffectEvent, useState } from 'react';
import { Alert, Linking } from 'react-native';
import { ListGroup, useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { usePocket } from '@/contexts/pocket-context';
import { REMINDER_HOURS } from '@/lib/pocket/settings';
import { recorderService, type AlertAccess } from '../../modules/pocket-recorder';
import { Icon } from './icon';
import { AppText } from './screen';
import { ChoiceList } from './settings-parts';
import { Sheet, SheetLead } from './sheet';

const hoursText = (hours: number) => hours === 1 ? '1 hour' : `${hours} hours`;

/** The first time the Pocket records while the app is open, offers to ask "Still recording?" later. iOS asks only once, so not before it makes sense. */
export function useReminderOffer() {
  const { recording, settings, changeSettings } = usePocket();
  const isRecording = Boolean(recording);
  const offer = useEffectEvent(async () => {
    if (!recorderService || settings.reminderOffered || !settings.reminderHours) return;
    if (await recorderService.alertAccess() !== 'undecided') return changeSettings({ reminderOffered: true });
    Alert.alert('Forget to stop sometimes?', `If your Pocket is still recording after ${hoursText(settings.reminderHours)}, Open Pocket can ask you, with a button to stop it.`, [
      { text: 'No, thanks', style: 'cancel', onPress: () => changeSettings({ reminderOffered: true, reminderHours: 0 }) },
      { text: 'Ask me', onPress: () => { changeSettings({ reminderOffered: true }); void recorderService!.askForAlerts(); } },
    ]);
  });
  useEffect(() => { if (isRecording) void offer(); }, [isRecording]);
}

/** Settings: after how many hours the iPhone asks. */
export function StillRecordingRow() {
  const { settings, changeSettings } = usePocket();
  const [open, setOpen] = useState(false);
  const [access, setAccess] = useState<AlertAccess>('undecided');
  const muted = useThemeColor('muted');
  useEffect(() => { void recorderService?.alertAccess().then(setAccess); }, [open]);
  if (!recorderService) return null;
  const hours = settings.reminderHours;
  const isBlocked = hours > 0 && access === 'denied';
  const choose = async (id: string) => {
    changeSettings({ reminderHours: Number(id), reminderOffered: true });
    if (id === '0') return setOpen(false);
    const allowed = access === 'undecided' ? await recorderService!.askForAlerts() : access === 'granted';
    setAccess(allowed ? 'granted' : 'denied');
    if (allowed) setOpen(false);
  };
  return <>
    <ListGroup.Item accessibilityRole="button" onPress={() => setOpen(true)}>
      <ListGroup.ItemPrefix><Icon name="timer-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Still recording?</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>{isBlocked ? 'Needs notifications' : hours ? `Asks you after ${hoursText(hours)}` : 'Never asks'}</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix />
    </ListGroup.Item>
    <Sheet title="Still recording?" visible={open} onClose={() => setOpen(false)}>
      <SheetLead>A notification asks when your Pocket keeps recording, with a button to stop it.</SheetLead>
      <ChoiceList label="times" selected={String(hours)} onSelect={id => void choose(id)}
        items={[...REMINDER_HOURS.map(value => ({ id: String(value), title: `After ${hoursText(value)}` })), { id: '0', title: 'Never' }]} />
      {isBlocked && <>
        <AppText className="text-sm leading-5 text-danger">Notifications are off for Open Pocket, so it can’t ask you.</AppText>
        <Button size="sm" variant="secondary" className="self-start" onPress={() => void Linking.openSettings()}>Turn on in Settings</Button>
      </>}
      {hours > 0 && !settings.autoDownload && <AppText className="text-sm leading-5 text-muted">
        “Get new recordings” is off, so your iPhone only notices recordings that you start with it, or that begin while Open Pocket is open.
      </AppText>}
    </Sheet>
  </>;
}
