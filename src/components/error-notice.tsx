import { useEffect } from 'react';
import { Alert, Linking } from 'react-native';
import { usePocket } from '@/contexts/pocket-context';
import { forbiddenError } from '@/lib/pocket/protocol';

const FORBIDDEN = forbiddenError().message;

/** Shows Pocket errors as one native alert; mounted once at the root so tabs don't duplicate it. */
export function ErrorAlert() {
  const { error, clearError } = usePocket();
  useEffect(() => {
    if (!error) return;
    Alert.alert('Something went wrong', error, error === FORBIDDEN ? [
      { text: 'Not now', style: 'cancel', onPress: clearError },
      { text: 'Open Settings', isPreferred: true, onPress: () => { clearError(); void Linking.openSettings(); } },
    ] : [{ text: 'OK', onPress: clearError }], { cancelable: false });
  }, [error, clearError]);
  return null;
}
