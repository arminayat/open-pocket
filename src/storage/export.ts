import { NO_EXPORT, parseExport, type ExportRecords } from '@/lib/export/state';
import { publishSnapshot, readSnapshot } from './index-snapshots';
import { snapshotFolder } from './snapshot-folder';

export function loadExport(): Promise<ExportRecords> {
  return readSnapshot(snapshotFolder('export'), parseExport, NO_EXPORT, true);
}

export async function saveExport(value: ExportRecords): Promise<void> {
  publishSnapshot(snapshotFolder('export'), value);
}
