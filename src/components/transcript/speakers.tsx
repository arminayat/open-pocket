import { View } from 'react-native';
import { Button } from '@/components/button';
import { useAppTheme } from '@/contexts/app-theme-context';

/** One colour per speaker, readable as text on the page in either theme. The name is always there too. */
const LIGHT = ['#1D4ED8', '#B45309', '#047857', '#BE185D', '#6D28D9', '#0E7490'];
const DARK = ['#93C5FD', '#FCD34D', '#6EE7B7', '#F9A8D4', '#C4B5FD', '#67E8F9'];

export function useSpeakerColor() {
  const { isDark } = useAppTheme();
  const colors = isDark ? DARK : LIGHT;
  return (speaker: number) => colors[speaker % colors.length];
}

/** Names to pick with one tap. */
export function NameChips({ names, selected, onSelect, children }:
  { names: { key: string; label: string }[]; selected?: string; onSelect(key: string): void; children?: React.ReactNode }) {
  return (
    <View className="flex-row flex-wrap gap-2">
      {names.map(({ key, label }) => <Button key={key} size="sm" variant={key === selected ? 'primary' : 'secondary'}
        accessibilityState={{ selected: key === selected }} onPress={() => onSelect(key)}>{label}</Button>)}
      {children}
    </View>
  );
}
