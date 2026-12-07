import { useEffect, useState } from 'react';
import * as Clipboard from 'expo-clipboard';

export type CopyState = 'idle' | 'copied' | 'failed';

/** Copies text to the clipboard; the state reads Copied (or failed) for two seconds. */
export function useCopy(text: string) {
  const [state, setState] = useState<CopyState>('idle');
  useEffect(() => {
    if (state === 'idle') return;
    const timer = setTimeout(() => setState('idle'), 2000);
    return () => clearTimeout(timer);
  }, [state]);
  const copy = async () => {
    try { await Clipboard.setStringAsync(text); setState('copied'); }
    catch { setState('failed'); }
  };
  return { state, copy: () => void copy() };
}
