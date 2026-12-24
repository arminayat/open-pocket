import { Share, View } from 'react-native';
import { useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { Icon } from '@/components/icon';
import { useICloudSwitch } from '@/components/icloud-settings';
import { AppText } from '@/components/screen';
import { Sheet, SheetLead, SheetStep } from '@/components/sheet';
import { useICloud } from '@/contexts/icloud-context';
import { usePocket } from '@/contexts/pocket-context';

const HEX_URL = 'https://anoma.ly/hex/';
const MAC_APP_URL = 'https://testflight.apple.com/join/qkq1GB2v';

/** What to do once for Hex to transcribe every new recording on the Mac. */
export function HexSheet({ visible, onClose }: { visible: boolean; onClose(): void }) {
  const cloud = useICloud();
  const turnOn = useICloudSwitch();
  const { transcriber } = usePocket();
  const success = useThemeColor('success');
  const send = () => void Share.share({ message: `For your Mac:\nHex: ${HEX_URL}\nOpen Pocket: ${MAC_APP_URL}` });
  return (
    <Sheet title="Hex on your Mac" visible={visible} onClose={onClose}>
      <SheetLead>{transcriber
        ? `${transcriber.name || 'Your Mac'} transcribes every new recording with Hex. The text appears here through iCloud.`
        : 'Hex is a free app that transcribes on your Mac, without a cloud. Open Pocket gives it every new recording, and the text appears here.'}</SheetLead>
      {!transcriber && <View className="gap-4 pt-1">
        <SheetStep number={1} action={<Button size="sm" variant="secondary" onPress={send}>Send the links to your Mac</Button>}>
          Install Hex and Open Pocket on your Mac.</SheetStep>
        <SheetStep number={2}>Open Recordings in Open Pocket on the Mac and turn on “Transcribe with Hex”.</SheetStep>
        <SheetStep number={3} action={cloud.enabled
          ? <View className="flex-row items-center gap-1.5"><Icon name="checkmark-circle" size={18} color={success} /><AppText className="text-sm">On</AppText></View>
          : <Button size="sm" variant="secondary" isDisabled={cloud.loading || cloud.saving} onPress={() => turnOn(true)}>Turn on iCloud sync</Button>}>
          Turn on iCloud sync on this iPhone. It carries the recordings and the text.</SheetStep>
      </View>}
      {!transcriber && cloud.error && <AppText className="text-sm text-danger" accessibilityRole="alert">{cloud.error}</AppText>}
    </Sheet>
  );
}
