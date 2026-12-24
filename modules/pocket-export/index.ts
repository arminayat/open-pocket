import { requireOptionalNativeModule } from 'expo';
import { Platform } from 'react-native';

export interface ExportFolder {
  /** Opens the folder again after a restart. Kept on this iPhone only. */
  bookmark: string;
  name: string;
  path: string;
  /** An Obsidian vault: notes go into its `Open Pocket` folder. */
  vault: boolean;
}
/** `edited`, `gone`: the person changed, moved or deleted the note, so it was left alone. `waiting`: iCloud still downloads it. */
export type NoteOutcome = 'written' | 'unchanged' | 'edited' | 'gone' | 'waiting';
export type RemindersAccess = 'granted' | 'denied' | 'undecided';
export interface ReminderList { id: string; title: string; isDefault: boolean }

export interface NativeExport {
  pickFolder(): Promise<ExportFolder | null>;
  open(bookmark: string): Promise<ExportFolder>;
  /** `known`: this iPhone wrote the note before, and something in it has changed since. */
  write(note: string, known: boolean, audioUri: string | null): Promise<NoteOutcome>;
  close(): Promise<void>;
  remindersAccess(): RemindersAccess;
  askReminders(): Promise<boolean>;
  reminderLists(): Promise<ReminderList[]>;
  /** Titles of the reminders made from a recording, finished ones included. */
  reminderTitles(link: string): Promise<string[]>;
  addReminders(todos: { text: string; due: string | null }[], note: string, link: string, list: string | null): Promise<void>;
}

const native = requireOptionalNativeModule<NativeExport>('PocketExport');

export function requireExportNative(): NativeExport {
  if (Platform.OS !== 'ios' || !native) throw new Error('Export needs the latest Open Pocket iPhone development build.');
  return native;
}
