import { useState } from 'react';
import { Pressable, View } from 'react-native';
import { ListGroup, useThemeColor } from 'heroui-native';
import { usePocket } from '@/contexts/pocket-context';
import { Icon } from './icon';
import { AppText } from './screen';
import { Sheet, SheetLead, SheetPoint } from './sheet';
import { useCopy } from './use-copy';

/** First and last two characters, as the Mac app shows its saved key. */
function masked(key: string) {
  return `${key.slice(0, 2)}${'•'.repeat(Math.max(key.length - 4, 0))}${key.slice(-2)}`;
}

/** The key, hidden until shown, in a fixed-width font so 0 and O, l and 1 look different. */
function KeyField({ value }: { value: string }) {
  const [shown, setShown] = useState(false);
  const muted = useThemeColor('muted');
  return (
    <View className="flex-row items-center gap-3 rounded-xl bg-surface-secondary px-4 py-3">
      <AppText selectable={shown} className="flex-1 text-lg" style={{ fontFamily: 'Menlo', letterSpacing: 1 }}
        accessibilityLabel={shown ? `Key: ${value.split('').join(' ')}` : 'Key, hidden'}>
        {shown ? value : masked(value)}
      </AppText>
      <Pressable accessibilityRole="button" accessibilityLabel={shown ? 'Hide key' : 'Show key'} hitSlop={12}
        onPress={() => setShown(!shown)} className="active:opacity-50">
        <Icon name={shown ? 'eye-off-outline' : 'eye-outline'} size={22} color={muted} />
      </Pressable>
    </View>
  );
}

/** Under the recorder card: hands the key this recorder accepted to Open Pocket for Mac by copy and paste. */
export function MacKeyRow() {
  const pocket = usePocket();
  const muted = useThemeColor('muted');
  const [open, setOpen] = useState(false);
  const key = pocket.saved?.key;
  const { state, copy } = useCopy(key ?? '');
  if (!key) return null;
  return <>
    <ListGroup.Item accessibilityRole="button" onPress={() => setOpen(true)}>
      <ListGroup.ItemPrefix><Icon name="laptop-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Open Pocket for Mac</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>Copy your Pocket’s key to your Mac</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix />
    </ListGroup.Item>
    <Sheet title="Use Pocket on your Mac" visible={open} onClose={() => setOpen(false)}
      primary={{ label: state === 'copied' ? 'Copied' : state === 'failed' ? 'Copy failed' : 'Copy key', onPress: copy }}>
      <SheetLead>Open Pocket for Mac connects with the same key your Pocket accepted here.</SheetLead>
      <KeyField value={key} />
      <View className="gap-3 pt-1">
        <SheetPoint icon="download-outline">Get the Mac app from the same TestFlight beta, or from github.com/arminayat/open-pocket.</SheetPoint>
        <SheetPoint icon="cloud-outline">With iCloud Keychain on and the same Apple Account, the TestFlight Mac app gets this key by itself.</SheetPoint>
        <SheetPoint icon="copy-outline">Otherwise copy the key. On the Mac, open Other ways to add the key in the first setup step and click Paste key. With the same Apple Account on both, your Mac can paste what this iPhone copied.</SheetPoint>
        <SheetPoint icon="bluetooth">Pocket connects to one device at a time. Turn on Share Pocket with my Mac in Settings, and close Open Pocket here when your Mac should have it.</SheetPoint>
        <SheetPoint icon="lock-closed-outline">Keep it private: anyone with this key can connect to your Pocket.</SheetPoint>
      </View>
    </Sheet>
  </>;
}
