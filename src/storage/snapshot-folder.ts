import { Directory, File, Paths } from 'expo-file-system';
import type { IndexStorage } from './index-snapshots';

/** A folder in the app's documents that holds the numbered snapshots of one list. */
export function snapshotFolder(name: string): IndexStorage {
  const folder = new Directory(Paths.document, name);
  folder.create({ idempotent: true, intermediates: true });
  return {
    list: () => folder.list().filter((item): item is File => item instanceof File).map(item => item.name),
    read: file => new File(folder, file).text(),
    write: (file, text) => new File(folder, file).write(text),
    // Not `move`, which only promises to: the older snapshots go as soon as this returns.
    move: (from, to) => new File(folder, from).moveSync(new File(folder, to)),
    remove: name => { const file = new File(folder, name); if (file.exists) file.delete(); },
  };
}
