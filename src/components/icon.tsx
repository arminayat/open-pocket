import { Ionicons } from '@expo/vector-icons';

type IconProps = React.ComponentProps<typeof Ionicons>;
export type IconName = IconProps['name'];

/** A symbol next to words that say the same. VoiceOver would read out its character in the icon font, so it skips it. */
export function Icon(props: IconProps) {
  return <Ionicons accessibilityElementsHidden {...props} />;
}
