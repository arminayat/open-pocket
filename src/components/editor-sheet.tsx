import { useEffect } from 'react';
import { Alert, Modal, View } from 'react-native';
import { useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { setOpenEditor } from '@/lib/open-editor';
import { AppText, TITLE_FONT, useSideMargins } from './screen';

/**
 * A native page sheet for writing something. It closes only through Cancel, which asks before dropping changes, or a
 * successful Save, never by an accidental swipe.
 */
export function EditorSheet({ title, visible, dirty, saving = false, canSave = true, saveLabel = 'Save', problem, onCancel, onSave, onShow, children }: {
  title: string; visible: boolean; dirty: boolean; saving?: boolean; canSave?: boolean; saveLabel?: string;
  /** Why the last try to save didn't work. */
  problem?: string | null;
  onCancel(): void; onSave(): void; onShow?(): void; children: React.ReactNode;
}) {
  const background = useThemeColor('background');
  const margins = useSideMargins(0);
  const cancel = () => new Promise<boolean>(answer => {
    const close = () => { onCancel(); answer(true); };
    if (!dirty) { close(); return; }
    Alert.alert('Discard changes?', 'What you changed here will be lost.', [
      { text: 'Keep editing', style: 'cancel', onPress: () => answer(false) },
      { text: 'Discard', style: 'destructive', onPress: close },
    ]);
  });
  useEffect(() => {
    if (!visible) return;
    setOpenEditor(cancel);
    return () => setOpenEditor(null);
  });
  return (
    <Modal visible={visible} animationType="slide" presentationStyle="pageSheet" allowSwipeDismissal={false} onRequestClose={cancel} onShow={onShow}>
      <View style={{ flex: 1, backgroundColor: background, ...margins }}>
        <View className="flex-row items-center justify-between gap-2 px-3 pb-2 pt-4">
          <Button size="sm" variant="ghost" isDisabled={saving} onPress={cancel}>Cancel</Button>
          <AppText accessibilityRole="header" className="flex-1 text-center text-2xl" numberOfLines={1} style={{ fontFamily: TITLE_FONT }}>{title}</AppText>
          <Button size="sm" variant="primary" isDisabled={saving || !canSave} onPress={onSave}>{saving ? 'Saving…' : saveLabel}</Button>
        </View>
        {problem && <AppText className="px-5 pb-2 text-sm leading-5 text-danger" accessibilityRole="alert">{problem}</AppText>}
        {children}
      </View>
    </Modal>
  );
}
