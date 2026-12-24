import { leaveEditor } from '@/lib/open-editor';

/** Links come from exported notes, Reminders and the Lock Screen, also while somebody is writing here. Without a path nothing happens. */
export function redirectSystemPath({ path, initial }: { path: string; initial: boolean }): string | Promise<string> {
  return initial ? path : leaveEditor().then(isFree => isFree ? path : '');
}
