// Shiki, for JavaScriptCore. README.md says how to rebuild shiki.js from this file.
import { createHighlighterCoreSync } from 'shiki/core';
import { createJavaScriptRegexEngine } from 'shiki/engine/javascript';
import html from 'shiki/langs/html.mjs';
import light from 'shiki/themes/github-light.mjs';
import dark from 'shiki/themes/github-dark.mjs';

const shiki = createHighlighterCoreSync({ langs: [html], themes: [light, dark], engine: createJavaScriptRegexEngine() });
// [text, light color, dark color] for every token, as JSON.
globalThis.highlight = code => JSON.stringify(
  shiki.codeToTokensWithThemes(code, { lang: 'html', themes: { light: 'github-light', dark: 'github-dark' }, tokenizeMaxLineLength: 0 })
    .flatMap((line, i) => [...(i ? [['\n', '', '']] : []), ...line.map(t => [t.content, t.variants.light.color ?? '', t.variants.dark.color ?? ''])]));
