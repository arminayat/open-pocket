import { useState } from 'react';
import { View } from 'react-native';
import { ActionButton } from '@/components/action-button';
import { ChoiceList, Section } from '@/components/settings-parts';
import { useAi } from '@/contexts/ai-context';
import { allStyles, MAX_STYLES, type SummaryStyle } from '@/lib/ai/styles';
import { newStyle, StyleEditor } from './style-editor';
import { styleNote } from './summary-sheet';

/** The style new summaries use, and the person's own ones. */
export function SummaryStyleSection() {
  const ai = useAi();
  const [editing, setEditing] = useState<{ style: SummaryStyle; isNew: boolean } | null>(null);
  const { own, selected } = ai.styles;
  return (
    <Section title="Summary style" footer="For new summaries. When you write one yourself, you can pick another style just for it.">
      <ChoiceList label="styles" selected={selected} disabled={ai.loading} onSelect={id => void ai.selectStyle(id)}
        items={allStyles(own).map(style => ({ id: style.id, title: style.name, description: styleNote(style),
          ...(own.some(item => item.id === style.id) ? { onEdit: () => setEditing({ style, isNew: false }) } : {}) }))} />
      {own.length < MAX_STYLES && <View className="items-start pt-1">
        <ActionButton icon="add" label="Add your own style" onPress={() => setEditing({ style: newStyle(), isNew: true })} />
      </View>}
      {editing && <StyleEditor key={editing.style.id} {...editing} onClose={() => setEditing(null)} />}
    </Section>
  );
}
