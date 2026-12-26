// Splits code into colored pieces with Shiki. Only parts/Code.tsx loads this, when there's code to show.
// It uses Shiki's JavaScript engine: the usual one is WebAssembly, which the security policy in public/_headers blocks.
import { createCssVariablesTheme, createHighlighterCore } from "shiki/core";
import { createJavaScriptRegexEngine } from "shiki/engine/javascript";
import json from "shiki/langs/json.mjs";
import shell from "shiki/langs/shellscript.mjs";

export type Lang = "json" | "shellscript";
/** Each piece's color is a CSS variable, which the dashboard's style.css sets. */
export type Line = { content: string; color?: string }[];

const highlighter = createHighlighterCore({ themes: [createCssVariablesTheme()], langs: [json, shell], engine: createJavaScriptRegexEngine() });

export const highlight = async (text: string, lang: Lang): Promise<Line[]> => (await highlighter).codeToTokensBase(text, { lang, theme: "css-variables" });
