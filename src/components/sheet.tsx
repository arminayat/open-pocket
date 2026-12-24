import { useState } from 'react';
import { useWindowDimensions, View, type LayoutChangeEvent } from 'react-native';
import { BottomSheet, useThemeColor } from 'heroui-native';
import { BottomSheetScrollView } from '@gorhom/bottom-sheet';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { Button } from '@/components/button';
import { Icon, type IconName } from './icon';
import { AppText, TITLE_FONT } from './screen';

export interface SheetAction { label: string; onPress(): void; isDisabled?: boolean }

/** Sheet copy: one short lead sentence, then a few points. Keep each point to one idea. */
export function SheetLead({ children }: { children: React.ReactNode }) {
  return <AppText className="text-base leading-6">{children}</AppText>;
}

export function SheetPoint({ icon, children }: { icon: IconName; children: React.ReactNode }) {
  const muted = useThemeColor('muted');
  return (
    <View className="flex-row items-start gap-3">
      {/* A box one text line tall, so the icon centres on the first line whatever the glyph's own padding. */}
      <View style={{ height: 20 }} className="justify-center">
        <Icon name={icon} size={18} color={muted} />
      </View>
      <AppText className="flex-1 text-sm leading-5 text-muted">{children}</AppText>
    </View>
  );
}

/** One thing to do, in order, with the button that does it underneath. */
export function SheetStep({ number, action, children }: { number: number; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <View className="flex-row items-start gap-3">
      <View className="h-6 w-6 items-center justify-center rounded-full bg-foreground">
        <AppText className="text-xs text-background" style={{ fontFamily: 'Inter_600SemiBold' }} maxFontSizeMultiplier={1.2}>{number}</AppText>
      </View>
      <View className="flex-1 items-start gap-2 pt-0.5">
        <AppText className="text-sm leading-5">{children}</AppText>
        {action}
      </View>
    </View>
  );
}

/** What a sheet has above and below its content: the handle and HeroUI's padding. */
const AROUND = 24 + 20 + 12;

/**
 * A bottom sheet with its actions in one row at the bottom, within thumb reach: a secondary (Close unless given)
 * and a primary, or a single Done. It is as tall as its content. Content that doesn't fit, on a small iPhone or with
 * larger text, gets a fixed 85% sheet that scrolls above the actions, as HeroUI recommends, since a scroll view cannot
 * be measured for dynamic sizing. `scrollable` says so in advance, for content that only comes when the sheet opens.
 * Swiping down or tapping outside also closes it. HeroUI's container supplies the padding.
 * `accessible={false}`: otherwise VoiceOver reads the whole sheet as one element and can't reach its buttons.
 */
export function Sheet({ title, visible, onClose, primary, secondary, scrollable = false, children }: {
  title: string; visible: boolean; onClose(): void; primary?: SheetAction; secondary?: SheetAction;
  scrollable?: boolean; children: React.ReactNode;
}) {
  // A closed sheet waits just below the window. When the window grows, on an iPhone that unfolds or turns, it would
  // look in from the bottom, so a new one takes its place. An open one is left alone.
  const { width, height, fontScale } = useWindowDimensions();
  const { top, bottom } = useSafeAreaInsets();
  const now = `${width} ${height} ${fontScale}`;
  const [place, setPlace] = useState(now);
  const [isTall, setIsTall] = useState(false);
  if (!visible && place !== now) { setPlace(now); setIsTall(false); }
  const measure = ({ nativeEvent: { layout } }: LayoutChangeEvent) => { if (layout.height > height - top - bottom - AROUND) setIsTall(true); };
  const main = primary ?? { label: 'Done', onPress: onClose };
  const other = primary ? secondary ?? { label: 'Close', onPress: onClose } : undefined;
  const heading = <AppText accessibilityRole="header" className="text-3xl" style={{ fontFamily: TITLE_FONT }}>{title}</AppText>;
  const actions = (
    <View className="flex-row gap-3 pt-6">
      {other && <Button className="flex-1" variant="secondary" isDisabled={other.isDisabled} onPress={other.onPress}>{other.label}</Button>}
      <Button className="flex-1" variant="primary" isDisabled={main.isDisabled} onPress={main.onPress}>{main.label}</Button>
    </View>
  );
  return (
    // Its place in the page is empty; out of the flow, it adds no gap there.
    <BottomSheet key={place} style={{ position: 'absolute' }} isOpen={visible} onOpenChange={open => { if (!open) onClose(); }}>
      <BottomSheet.Portal>
        <BottomSheet.Overlay />
        {scrollable || isTall ? (
          <BottomSheet.Content accessible={false} snapPoints={['85%']} enableDynamicSizing={false} enableOverDrag={false} contentContainerClassName="h-full">
            <BottomSheetScrollView style={{ flex: 1 }} contentContainerStyle={{ gap: 12 }}>
              {heading}
              {children}
            </BottomSheetScrollView>
            {actions}
          </BottomSheet.Content>
        ) : (
          <BottomSheet.Content accessible={false}>
            <View onLayout={measure}>
              <View className="gap-3">
                {heading}
                {children}
              </View>
              {actions}
            </View>
          </BottomSheet.Content>
        )}
      </BottomSheet.Portal>
    </BottomSheet>
  );
}
