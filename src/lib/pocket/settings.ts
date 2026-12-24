export interface AppSettings {
  /** Download each recording found on the recorder over Bluetooth without user action. */
  autoDownload: boolean;
  /** Asks "Still recording?" after this many hours; 0 never does. */
  reminderHours: number;
  /** Whether the person was asked about that reminder. */
  reminderOffered: boolean;
  /** Let go of the recorder in the background so a Mac can connect. Null: as iCloud says, when a Mac uses the same Pocket. */
  sharesPocket: boolean | null;
}

export const REMINDER_HOURS = [1, 2, 3, 4, 8] as const;
export const DEFAULT_SETTINGS: AppSettings = { autoDownload: true, reminderHours: 2, reminderOffered: false, sharesPocket: null };

export function parseSettings(text: string): AppSettings {
  try {
    const value = JSON.parse(text) as Partial<AppSettings>;
    return {
      autoDownload: typeof value.autoDownload === 'boolean' ? value.autoDownload : DEFAULT_SETTINGS.autoDownload,
      reminderHours: value.reminderHours === 0 || REMINDER_HOURS.some(hours => hours === value.reminderHours) ? value.reminderHours! : DEFAULT_SETTINGS.reminderHours,
      reminderOffered: value.reminderOffered === true,
      sharesPocket: typeof value.sharesPocket === 'boolean' ? value.sharesPocket : null,
    };
  } catch { return DEFAULT_SETTINGS; }
}
