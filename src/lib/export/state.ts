import type { ExportFolder } from '../../../modules/pocket-export';

export interface ExportRecords {
  folder: ExportFolder | null;
  /** The folder `exported` is about; choosing it again doesn't bring back notes the person deleted there. */
  path: string;
  /** The version of each recording its note was written from; empty when it has to be written once more. */
  exported: Record<string, string>;
  /** Copy the MP3 beside each note. */
  audio: boolean;
  /** Add the to-dos of new summaries to Reminders without being asked. */
  autoReminders: boolean;
  /** The list for reminders; null for the one Reminders uses for new ones. */
  list: { id: string; title: string } | null;
}

export const NO_EXPORT: ExportRecords = { folder: null, path: '', exported: {}, audio: false, autoReminders: false, list: null };

const text = (value: unknown, limit: number): value is string => typeof value === 'string' && value.length > 0 && value.length <= limit;

export function parseExport(value: unknown): ExportRecords {
  const item = value && typeof value === 'object' ? value as Partial<ExportRecords> : {};
  const { folder, list } = item;
  return {
    folder: folder && text(folder.bookmark, 100_000) && text(folder.name, 1000) && text(folder.path, 10_000)
      ? { bookmark: folder.bookmark, name: folder.name, path: folder.path, vault: folder.vault === true } : null,
    path: text(item.path, 10_000) ? item.path : '',
    exported: Object.fromEntries(Object.entries(item.exported ?? {}).filter(([id, version]) => text(id, 200) && typeof version === 'string')),
    audio: item.audio === true,
    autoReminders: item.autoReminders === true,
    list: list && text(list.id, 1000) && typeof list.title === 'string' ? { id: list.id, title: list.title } : null,
  };
}
