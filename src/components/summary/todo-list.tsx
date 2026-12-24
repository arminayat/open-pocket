import { Pressable, View } from 'react-native';
import { useThemeColor } from 'heroui-native';
import { Icon } from '@/components/icon';
import { ActionButton } from '@/components/action-button';
import { useReminders } from '@/components/export/use-reminders';
import { AppText } from '@/components/screen';
import { dueDay, type Todo } from '@/lib/ai/todos';
import type { LocalRecording } from '@/lib/pocket/types';

/** What the recording left to do. A tap adds one to Reminders, where it is ticked off. */
export function TodoList({ recording, title, todos }: { recording: LocalRecording; title: string | undefined; todos: Todo[] }) {
  const { added, busy, add } = useReminders(recording, title);
  const [accent, muted] = useThemeColor(['accent', 'muted']);
  const left = todos.filter(todo => !added.has(todo.text));
  return (
    <View className="gap-3 border-t border-separator pt-4">
      <AppText accessibilityRole="header" className="text-sm" style={{ fontFamily: 'Inter_600SemiBold' }}>To-dos</AppText>
      <View className="gap-1">
        {todos.map((todo, index) => {
          const there = added.has(todo.text);
          const about = [todo.due && dueDay(todo.due), there && 'In Reminders'].filter(Boolean).join(' · ');
          return <Pressable key={index} accessibilityRole="button" disabled={there || busy} onPress={() => add([todo])}
            accessibilityLabel={[todo.text, about].filter(Boolean).join(', ')} accessibilityHint={there ? undefined : 'Adds it to Reminders'}
            className="min-h-11 flex-row items-start gap-3 py-1.5 active:opacity-50">
            {/* No tick: it's in Reminders, but not done. */}
            <Icon name={there ? 'list-circle-outline' : 'add-circle-outline'} size={22} color={there ? muted : accent} />
            <View className="flex-1 gap-0.5">
              <AppText style={{ fontSize: 15, lineHeight: 22 }}>{todo.text}</AppText>
              {Boolean(about) && <AppText className="text-xs text-muted">{about}</AppText>}
            </View>
          </Pressable>;
        })}
      </View>
      {left.length > 0 && <View className="items-start">
        <ActionButton icon="list-outline" isDisabled={busy} onPress={() => add(left)}
          label={left.length > 1 ? `Add ${left.length === todos.length ? 'all' : `the other ${left.length}`} to Reminders` : 'Add to Reminders'} />
      </View>}
    </View>
  );
}
