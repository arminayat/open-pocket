import { File, Paths } from 'expo-file-system';
import { DEFAULT_SETTINGS, parseSettings, type AppSettings } from '@/lib/pocket/settings';

const settingsFile = () => new File(Paths.document, 'settings.json');

export async function loadSettings(): Promise<AppSettings> {
  const file = settingsFile();
  return file.exists ? parseSettings(await file.text()) : DEFAULT_SETTINGS;
}

export function saveSettings(settings: AppSettings): void {
  settingsFile().write(JSON.stringify(settings));
}
