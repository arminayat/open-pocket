import { useState } from 'react';
import { Platform, View } from 'react-native';
import { ListGroup, useThemeColor } from 'heroui-native';
import { Icon, type IconName } from './icon';
import { AppText } from './screen';
import { Sheet, SheetLead } from './sheet';
import { recorderService } from '../../modules/pocket-recorder';

function Place({ icon, name, children }: { icon: IconName; name: string; children: React.ReactNode }) {
  const foreground = useThemeColor('foreground');
  return (
    <View className="flex-row items-start gap-3">
      <View className="size-9 items-center justify-center rounded-xl bg-surface-secondary"><Icon name={icon} size={18} color={foreground} /></View>
      <View className="flex-1 gap-0.5">
        <AppText style={{ fontFamily: 'Inter_600SemiBold' }}>{name}</AppText>
        <AppText className="text-sm leading-5 text-muted">{children}</AppText>
      </View>
    </View>
  );
}

/** Settings: the ways to start the Pocket without opening the app, and how to set each one up. */
export function StartAnywhereRow() {
  const [open, setOpen] = useState(false);
  const muted = useThemeColor('muted');
  if (!recorderService) return null;
  /** Controls need iOS 18, on a watch watchOS 26. */
  const hasControls = Number.parseInt(String(Platform.Version), 10) >= 18;
  return <>
    <ListGroup.Item accessibilityRole="button" onPress={() => setOpen(true)}>
      <ListGroup.ItemPrefix><Icon name="lock-closed-outline" size={20} color={muted} /></ListGroup.ItemPrefix>
      <ListGroup.ItemContent>
        <ListGroup.ItemTitle>Record without opening the app</ListGroup.ItemTitle>
        <ListGroup.ItemDescription>{hasControls ? 'Lock Screen, Control Center, Siri and Watch' : 'With Siri and Shortcuts'}</ListGroup.ItemDescription>
      </ListGroup.ItemContent>
      <ListGroup.ItemSuffix />
    </ListGroup.Item>
    <Sheet title="Record from anywhere" visible={open} onClose={() => setOpen(false)}>
      <SheetLead>{hasControls ? 'Add “Record with Pocket” where you want it. Your Pocket only has to be near your iPhone.' : 'Your Pocket only has to be near your iPhone.'}</SheetLead>
      <View className="gap-4 pt-1">
        {hasControls && <>
          <Place icon="options-outline" name="Control Center">Swipe down, tap + at the top, then Add a Control. Search for Open Pocket.</Place>
          <Place icon="lock-closed-outline" name="Lock Screen">Touch and hold the Lock Screen, tap Customize, remove a button at the bottom and add this one.</Place>
          <Place icon="phone-portrait-outline" name="Action button">In iPhone Settings › Action Button, choose Controls.</Place>
          <Place icon="watch-outline" name="Apple Watch">With watchOS 26 or later, add it to Control Center on the watch.</Place>
        </>}
        <Place icon="mic-outline" name="Siri and Shortcuts">Say “Record with Open Pocket”, or use Start Recording in a shortcut.</Place>
      </View>
    </Sheet>
  </>;
}
