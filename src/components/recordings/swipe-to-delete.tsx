import { useRef } from 'react';
import { Pressable } from 'react-native';
import { useThemeColor } from 'heroui-native';
import Swipeable, { type SwipeableMethods } from 'react-native-gesture-handler/ReanimatedSwipeable';
import { Icon } from '@/components/icon';

const WIDTH = 80;

/** The row that shows Delete now. Only one does, and scrolling hides it again, like in Apple's apps. */
let openRow: SwipeableMethods | null = null;
export function closeOpenRow() { openRow?.close(); openRow = null; }

/** A row that shows Delete when it is swiped to the left, like in Apple's apps. */
export function SwipeToDelete({ onDelete, children }: { onDelete(): void; children: React.ReactNode }) {
  const row = useRef<SwipeableMethods>(null);
  const [danger, onDanger] = useThemeColor(['danger', 'danger-foreground']);
  return (
    <Swipeable ref={row} friction={1.5} rightThreshold={WIDTH / 2} overshootRight={false}
      onSwipeableWillOpen={() => { if (openRow !== row.current) closeOpenRow(); openRow = row.current; }}
      onSwipeableWillClose={() => { if (openRow === row.current) openRow = null; }} renderRightActions={() => (
      <Pressable accessibilityElementsHidden importantForAccessibility="no-hide-descendants" className="items-center justify-center active:opacity-70"
        style={{ width: WIDTH, backgroundColor: danger }} onPress={() => { row.current?.close(); onDelete(); }}>
        <Icon name="trash-outline" size={22} color={onDanger} />
      </Pressable>
    )}>{children}</Swipeable>
  );
}
