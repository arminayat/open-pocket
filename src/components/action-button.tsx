import { Button, useThemeColor } from 'heroui-native';
import { Icon, type IconName } from './icon';

type Props = Pick<React.ComponentProps<typeof Button>, 'onPress' | 'isDisabled' | 'accessibilityLiveRegion'> & {
  icon: IconName;
  label: string;
};

/** The recording page's small secondary action: an icon and a short label. */
export function ActionButton({ icon, label, ...props }: Props) {
  const color = useThemeColor('accent-soft-foreground');
  return (
    <Button size="sm" variant="secondary" className="max-w-full" accessibilityLabel={label} {...props}>
      <Icon name={icon} size={16} color={color} />
      <Button.Label className="shrink" numberOfLines={1} maxFontSizeMultiplier={1.3}>{label}</Button.Label>
    </Button>
  );
}
