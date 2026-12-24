import { Text, useWindowDimensions, type TextProps } from 'react-native';
import { useThemeColor } from 'heroui-native';
import { KeyboardAwareScrollView } from 'react-native-keyboard-controller';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

/** Every title (headers, cards, sheets) uses Instrument Serif; body text uses Inter. */
export const TITLE_FONT = 'InstrumentSerif_400Regular';

export function AppText({ className = '', style, ...props }: TextProps & { className?: string }) {
  return <Text {...props} className={`text-foreground ${className}`} style={[{ fontFamily: 'Inter_400Regular' }, style]} />;
}

/** Whether iOS shows text at one of its accessibility sizes, where things beside each other no longer fit. */
export function useLargeText(): boolean {
  return useWindowDimensions().fontScale > 1.5;
}

/** Margins that also keep clear of what iOS puts beside a page, such as the status area of a foldable iPhone. */
export function useSideMargins(margin = 22): { paddingLeft: number; paddingRight: number } {
  const { left, right } = useSafeAreaInsets();
  return { paddingLeft: margin + left, paddingRight: margin + right };
}

/**
 * Scroll content under the native large-title header; the inset lets the title collapse on scroll.
 * A focused text field scrolls above the keyboard.
 */
export function Screen({ subtitle, children }: { subtitle?: string; children: React.ReactNode }) {
  const background = useThemeColor('background');
  const margins = useSideMargins();
  return (
    <KeyboardAwareScrollView style={{ flex: 1, backgroundColor: background }} contentInsetAdjustmentBehavior="automatic"
      bottomOffset={24} keyboardShouldPersistTaps="handled"
      contentContainerStyle={{ paddingTop: 0, paddingBottom: 40, ...margins, gap: 18 }}>
      {subtitle && <AppText className="text-sm leading-5 text-muted">{subtitle}</AppText>}
      {children}
    </KeyboardAwareScrollView>
  );
}
