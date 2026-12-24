import * as SecureStore from 'expo-secure-store';
import { DEFAULT_AI_SETTINGS, parseAiSettings, parseSummaries, type AiSettings, type SummaryEntry } from '@/lib/ai/state';
import { DEFAULT_STYLES, parseStyles, type SummaryStyles } from '@/lib/ai/styles';
import { publishSnapshot, readSnapshot } from './index-snapshots';
import { snapshotFolder } from './snapshot-folder';

const STORE_KEY = 'openpocket.ai.v1';

export async function loadAiSettings(): Promise<AiSettings> {
  const text = await SecureStore.getItemAsync(STORE_KEY);
  return text ? parseAiSettings(text) : DEFAULT_AI_SETTINGS;
}

export async function saveAiSettings(value: AiSettings): Promise<void> {
  await SecureStore.setItemAsync(STORE_KEY, JSON.stringify(value), {
    keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY,
  });
}

/** `ai-summaries`, not `summaries`: that older folder held hand-written text, now notes. */
const storage = () => snapshotFolder('ai-summaries');

export function loadSummaries(): Promise<Record<string, SummaryEntry>> {
  return readSnapshot(storage(), parseSummaries, {});
}

export async function saveSummaries(entries: Record<string, SummaryEntry>): Promise<void> {
  publishSnapshot(storage(), Object.values(entries));
}

export function loadStyles(): Promise<SummaryStyles> {
  return readSnapshot(snapshotFolder('summary-styles'), parseStyles, DEFAULT_STYLES, true);
}

export async function saveStyles(value: SummaryStyles): Promise<void> {
  publishSnapshot(snapshotFolder('summary-styles'), value);
}
