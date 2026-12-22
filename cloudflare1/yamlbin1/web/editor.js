import { EditorView, keymap, lineNumbers, highlightActiveLine } from '@codemirror/view';
import { defaultKeymap, history, historyKeymap, indentWithTab } from '@codemirror/commands';
import { HighlightStyle, syntaxHighlighting } from '@codemirror/language';
import { yaml } from '@codemirror/lang-yaml';
import { tags as t } from '@lezer/highlight';

const colors = HighlightStyle.define([
  { tag: t.propertyName, color: '#603fcb' },
  { tag: [t.string, t.content], color: '#06765d' },
  { tag: [t.bool, t.number, t.null], color: '#bb4a13' },
  { tag: t.comment, color: '#77839c', fontStyle: 'italic' },
]);

export function openEditor(doc, onEdit) {
  return new EditorView({
    doc, parent: document.querySelector('#editor'),
    extensions: [
      yaml(), syntaxHighlighting(colors), lineNumbers(), highlightActiveLine(), history(),
      keymap.of([...defaultKeymap, ...historyKeymap, indentWithTab]),
      EditorView.contentAttributes.of({ 'aria-label': 'YAML document' }),
      EditorView.updateListener.of(update => { if (update.docChanged) onEdit(); }),
    ],
  });
}
