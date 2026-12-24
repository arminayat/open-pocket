import { useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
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
      <Button.Label>{label}</Button.Label>
    </Button>
  );
}
