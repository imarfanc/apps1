// Word suggestions, ported from Sources/Suggestions.swift (WordTracker), Sources/Words.swift (WordList),
// Sources/Learning.swift and the Predictor in Sources/Prediction.swift. When those change, change this
// in the same turn. Nothing here touches the network: the AI providers are acted out (see Predictor).

const isLetter = (character) => /\p{L}/u.test(character);
const joins = (character) => character === "'" || character === "’";

// ─── Learning.swift ──────────────────────────────────────────────────────────

/** Only ordinary words: no numbers, URLs, email addresses or long token-like strings. */
export function learnableWord(text) {
  text = text.replaceAll("’", "'");
  const characters = [...text];
  if (characters.length < 1 || characters.length > 32 || !isLetter(characters[0]) || !isLetter(characters.at(-1))) return null;
  if (!characters.every((character) => isLetter(character) || character === "'")) return null;
  if (characters.length === 1 && !["a", "i"].includes(text.toLowerCase())) return null;
  return text.toLowerCase();
}

export function contextWords(text) {
  const sentence = text.split(/[.!?\n\r\t]/).at(-1) ?? "";
  return sentence.split(/\s+/).filter(Boolean).slice(-2).map(learnableWord).filter(Boolean);
}

/** A bounded, inspectable statistical vocabulary. The app keeps it in a file; the preview in localStorage. */
export class LearnedVocabulary {
  constructor(storage, now = () => Date.now()) {
    this.storage = storage; // { load(): object|null, save(object) } or null for memory only
    this.now = now;
    this.snapshot = { version: 1, words: {}, sequences: {} };
    this.onChange = () => {};
    const saved = storage?.load();
    if (saved?.version === 1) {
      this.snapshot.words = Object.fromEntries(Object.entries(saved.words ?? {}).filter(([key, entry]) => learnableWord(key) === key && entry.count > 0));
      this.snapshot.sequences = Object.fromEntries(Object.entries(saved.sequences ?? {}).filter(([key, entry]) => {
        const words = key.split(" ");
        return words.length >= 2 && words.length <= 3 && words.every((word) => learnableWord(word) === word) && entry.count > 0;
      }));
    }
  }

  record(text, history) {
    const token = learnableWord(text);
    if (!token) return;
    const entry = (value, previous) => ({ text: value, count: Math.min((previous?.count ?? 0) + 1, 1_000_000), lastUsed: new Date(this.now()).toISOString() });
    this.snapshot.words[token] = entry(text, this.snapshot.words[token]);
    const prior = history.slice(-2).map(learnableWord).filter(Boolean);
    for (let length = 1; length <= 2; length++) {
      if (prior.length < length) continue;
      const phrase = [...prior.slice(-length), token].join(" ");
      this.snapshot.sequences[phrase] = entry(phrase, this.snapshot.sequences[phrase]);
    }
    this.trim();
    this.changed();
  }

  trim() {
    const bounded = (entries, limit) => {
      const list = Object.entries(entries);
      if (list.length <= limit) return entries;
      return Object.fromEntries(list.sort((a, b) => a[1].lastUsed === b[1].lastUsed ? (a[0] < b[0] ? -1 : 1) : (a[1].lastUsed > b[1].lastUsed ? -1 : 1)).slice(0, limit));
    };
    this.snapshot.words = bounded(this.snapshot.words, 5000);
    this.snapshot.sequences = bounded(this.snapshot.sequences, 12000);
  }

  /** Context matches dominate overall popularity; frequency and recency break ties. */
  candidates(context, prefix, limit = 32, contextOnly = false) {
    const prior = contextWords(context);
    prefix = prefix.toLowerCase();
    const scores = new Map(), contextual = new Set();
    for (const [word, entry] of Object.entries(this.snapshot.words)) {
      if (!word.startsWith(prefix) || word === prefix) continue;
      const age = Math.max(0, this.now() - Date.parse(entry.lastUsed)) / 1000 / 86400;
      scores.set(word, Math.log1p(entry.count) + 2 / (1 + age / 7));
    }
    for (let length = 1; length <= 2; length++) {
      if (prior.length < length) continue;
      const start = prior.slice(-length).join(" ") + " ";
      for (const [phrase, entry] of Object.entries(this.snapshot.sequences)) {
        if (!phrase.startsWith(start)) continue;
        const next = phrase.slice(start.length);
        if (next.includes(" ") || !next.startsWith(prefix) || next === prefix) continue;
        contextual.add(next);
        scores.set(next, (scores.get(next) ?? 0) + length * 12 * Math.log1p(entry.count));
      }
    }
    return [...scores].filter(([word]) => !contextOnly || contextual.has(word))
      .sort((a, b) => a[1] === b[1] ? (a[0] < b[0] ? -1 : 1) : b[1] - a[1])
      .slice(0, limit).map(([word]) => this.snapshot.words[word]?.text ?? word);
  }

  remove(word) {
    const token = learnableWord(word);
    if (!token) return;
    delete this.snapshot.words[token];
    this.snapshot.sequences = Object.fromEntries(Object.entries(this.snapshot.sequences).filter(([key]) => !key.split(" ").includes(token)));
    this.changed();
  }

  clear() { this.snapshot = { version: 1, words: {}, sequences: {} }; this.changed(); }

  /** DataBackup's merge: keeps the higher count and the newest timestamp. */
  merge(imported) {
    const merged = (current, added) => {
      const result = { ...current };
      for (const [key, entry] of Object.entries(added ?? {})) {
        const old = result[key];
        result[key] = !old ? entry : { text: entry.lastUsed > old.lastUsed ? entry.text : old.text, count: Math.max(old.count, entry.count), lastUsed: entry.lastUsed > old.lastUsed ? entry.lastUsed : old.lastUsed };
      }
      return result;
    };
    this.snapshot.words = merged(this.snapshot.words, imported.words);
    this.snapshot.sequences = merged(this.snapshot.sequences, imported.sequences);
    this.trim();
    this.changed();
  }

  rawJSON() {
    const sort = (object) => Object.fromEntries(Object.keys(object).sort().map((key) => [key, { count: object[key].count, lastUsed: object[key].lastUsed.replace(/\.\d+Z$/, "Z"), text: object[key].text }]));
    return JSON.stringify({ sequences: sort(this.snapshot.sequences), version: 1, words: sort(this.snapshot.words) }, null, 2);
  }

  changed() { this.storage?.save(this.snapshot); this.onChange(); }
}

/** Learns only completed words actually typed or explicitly accepted. */
export class LearningBuffer {
  constructor() { this.pending = ""; this.history = []; this.rejected = false; this.commit = () => {}; this.allow = () => true; }
  reset() { this.pending = ""; this.history = []; this.rejected = false; }
  deleteBackward() { if (!this.pending) { this.reset(); this.rejected = true; } else this.pending = this.pending.slice(0, -1); }
  accept(text) { this.pending = ""; this.rejected = false; this.typed(text + " "); }
  typed(text) {
    if ([...text].length > 64) { this.reset(); return; }
    for (const character of text) {
      if (/\s/.test(character)) {
        const token = this.pending.replace(/^[.,!?;:"()[\]]+|[.,!?;:"()[\]]+$/g, "");
        const endsSentence = /[.!?]$/.test(this.pending);
        if (!this.rejected && learnableWord(token) && this.allow()) {
          this.commit(token, this.history);
          this.history = [...this.history, token].slice(-2);
        } else if (this.pending || this.rejected) this.history = [];
        this.pending = ""; this.rejected = false;
        if (character === "\n" || character === "\r" || character === "\t" || endsSentence) this.history = [];
      } else {
        this.pending += character;
        if (this.pending.length > 64) { this.rejected = true; this.pending = this.pending.slice(-64); }
      }
    }
  }
}

// ─── Words.swift ─────────────────────────────────────────────────────────────

/** Resources/Words/english.txt, most common first. The app also falls back to /usr/share/dict/words; a browser cannot read it. */
export class WordList {
  constructor(text) { this.common = text.split("\n").map((line) => line.trim()).filter(Boolean); }
  frequent(limit) { return this.common.slice(0, limit); }
  candidates(typed, limit) {
    const prefix = typed.toLowerCase();
    if (!prefix) return [];
    const seen = new Set([prefix]);
    const matches = this.common.map((word) => word.toLowerCase()).filter((word) => word.startsWith(prefix) && !seen.has(word) && seen.add(word));
    return matches.slice(0, limit).map((word) => typed + word.slice(prefix.length));
  }
}

/** Seed sequences from Resources/Words/phrases.txt, kept apart from personal data. */
export class LocalCandidateBuilder {
  constructor(phrases) {
    this.seed = new LearnedVocabulary(null, () => 0);
    const buffer = new LearningBuffer();
    buffer.commit = (word, history) => this.seed.record(word, history);
    for (const line of phrases.split("\n")) {
      buffer.reset();
      for (const word of line.split(" ").filter(Boolean)) buffer.typed(word + " ");
    }
  }

  candidates(context, word, personal, dictionary, spelling, limit = 64) {
    const personalWords = personal?.candidates(context, word, 24) ?? [];
    const personalContext = personal?.candidates(context, word, 24, true) ?? [];
    const seedWords = this.seed.candidates(context, word, 24, true);
    const general = word ? dictionary.candidates(word, 48) : dictionary.frequent(64);
    const seen = new Set([word.toLowerCase()]);
    const result = [];
    for (const candidate of [...personalContext, ...seedWords, ...personalWords, ...spelling, ...general]) {
      if (!candidate || seen.has(candidate.toLowerCase())) continue;
      seen.add(candidate.toLowerCase());
      result.push(word && candidate.toLowerCase().startsWith(word.toLowerCase()) ? word + candidate.slice(word.length) : candidate);
      if (result.length >= limit) break;
    }
    return result;
  }
}

// ─── Suggestions.swift: WordTracker ──────────────────────────────────────────

export const CONTEXT_LIMIT = 300;

/** Follows the word being typed and the text before it, from keystrokes or a reading of the field. */
export class WordTracker {
  constructor() {
    this.word = ""; this.context = ""; this._keepsContext = false;
    this.onChange = () => {};
    this.learning = new LearningBuffer();
    this.learnsWords = false;
    // The macOS spelling service. A browser has none, so the preview offers no spelling completions.
    this.complete = () => [];
  }
  get keepsContext() { return this._keepsContext; }
  set keepsContext(value) { this._keepsContext = value; if (!value) this.set("", this.word); }

  set(context, word) {
    if (!this._keepsContext) context = "";
    if ([...context].length > CONTEXT_LIMIT) {
      context = [...context].slice(-CONTEXT_LIMIT).join("");
      const space = context.indexOf(" ");
      if (space >= 0) context = context.slice(space + 1);
    }
    if (context === this.context && word === this.word) return;
    this.context = context; this.word = word;
    this.onChange();
  }

  handle(input) {
    if (input.text !== undefined) this.typed(input.text);
    else if (input.deleteBackward) this.deleteBackward();
    else this.reset();
  }

  typed(text) {
    if (!text) return this.reset();
    if (this.learnsWords) this.learning.typed(text);
    let context = this.context, word = this.word;
    for (const character of text) {
      if (character === "\n" || character === "\r" || character === "\t") { context = ""; word = ""; }
      else if (isLetter(character) || (joins(character) && word)) word += character;
      else { context += word + character; word = ""; }
    }
    this.set(context, word);
  }

  deleteBackward() {
    this.learning.deleteBackward();
    let context = this.context, word = this.word;
    if (word) word = word.slice(0, -1);
    else if (context) {
      context = context.slice(0, -1);
      while (context && (isLetter(context.at(-1)) || joins(context.at(-1)))) { word = context.at(-1) + word; context = context.slice(0, -1); }
    }
    this.set(context, word);
  }

  reset() { this.learning.reset(); this.set("", ""); }

  /** Takes the text before the cursor as read from the field, when it agrees with how the typed text ends. */
  adopt(text) {
    if (!this._keepsContext) return;
    const tail = (this.context + this.word).slice(-2);
    if (tail && !text.endsWith(tail)) return;
    let context = text, word = "";
    while (context && (isLetter(context.at(-1)) || (joins(context.at(-1)) && word))) { word = context.at(-1) + word; context = context.slice(0, -1); }
    this.set(context, word);
  }

  accept(suggestion) {
    if (this.learnsWords) this.learning.accept(suggestion);
    this.set(this.context + suggestion + " ", "");
  }

  suggestions(limit) {
    if (!this.word) return [];
    const seen = new Set([this.word]);
    return this.complete(this.word).filter((word) => !seen.has(word) && seen.add(word)).slice(0, limit);
  }

  replacement(suggestion) {
    return suggestion.startsWith(this.word) ? { deleting: 0, text: suggestion.slice(this.word.length) + " " } : { deleting: [...this.word].length, text: suggestion + " " };
  }
}

// ─── Prediction.swift: providers and the Predictor ───────────────────────────

export const PROVIDERS = {
  off: { title: "Off", company: null, badge: null },
  apple: { title: "Apple Intelligence", company: null, badge: { name: "Apple", symbol: "apple.logo" } },
  haiku: { title: "Claude Haiku 5.5", company: "Anthropic", badge: { name: "Haiku", symbol: "sparkle" } },
  jev: { title: "Jev", company: "Typesafe", badge: { name: "Jev", symbol: "checklist" }, ranksOnly: true },
  openai: { title: "OpenAI Decisions", company: "OpenAI", badge: { name: "OpenAI", symbol: "hexagon" }, ranksOnly: true },
};
export const SUGGESTION_LIMIT = 6;
export const needsKey = (provider) => Boolean(PROVIDERS[provider]?.company);

/**
 * The pause-then-ask logic of Predictor, with the request acted out. Nothing is sent anywhere:
 * - Jev and OpenAI Decisions rank the candidates they are given. The preview answers the way the app's
 *   own `--render-predictions --split` demo does: the last four candidates, in reverse.
 * - Claude Haiku and Apple Intelligence write words. The preview answers with the first four local candidates.
 */
export class Predictor {
  constructor() {
    this.provider = "off";
    this.hasKey = () => false;
    this.predictsNextWord = true; this.predictsCurrentWord = true;
    this.delay = 300;
    this.activity = "idle"; this.status = null;
    this.session = {}; this.totals = {};
    this.lastLatency = null; this.lastCount = null;
    this.answers = new Map();
    this.onSuggestions = () => {}; this.onStatus = () => {}; this.onUsage = () => {};
  }
  setProvider(provider) { if (provider !== this.provider) { this.provider = provider; this.forget(); } }
  forget() {
    clearTimeout(this.timer);
    this.answers.clear();
    this.setActivity("idle");
    this.setStatus(this.provider === "apple" ? APPLE_PROBLEM : null);
  }
  setActivity(value) { if (value !== this.activity) { this.activity = value; this.onStatus(); } }
  setStatus(value) { if (value !== this.status) { this.status = value; this.onStatus(); } }
  static keyOf(query) { return JSON.stringify(query); }
  cached(query) { return this.answers.get(Predictor.keyOf(query)); }
  worthAsking(query) {
    if (query.word ? !this.predictsCurrentWord : !this.predictsNextWord) return false;
    if (PROVIDERS[this.provider].ranksOnly) return Boolean(query.context) && query.candidates.length > 1;
    return Boolean(query.word || query.context);
  }
  update(query) {
    clearTimeout(this.timer);
    if (this.activity === "asking") this.setActivity("idle");
    if (!query || this.provider === "off" || this.cached(query) || !this.worthAsking(query)) return;
    const provider = this.provider;
    if (provider === "apple" && APPLE_PROBLEM) { this.setStatus(APPLE_PROBLEM); return; }
    if (needsKey(provider) && !this.hasKey(provider)) {
      this.setStatus(`Add an API key, or click Test in Settings to unlock the saved key for ${PROVIDERS[provider].title}.`);
      return;
    }
    this.timer = setTimeout(() => {
      const started = performance.now();
      this.count(provider, (usage) => usage.sent++);
      this.setActivity("asking");
      // A pretend round trip, so the badge's yellow light shows.
      this.timer = setTimeout(() => {
        const words = PROVIDERS[provider].ranksOnly ? query.candidates.slice(-4).reverse() : query.local.slice(0, 4);
        this.count(provider, (usage) => usage.answered++);
        if (this.answers.size >= 64) this.answers.clear();
        this.answers.set(Predictor.keyOf(query), words);
        this.lastLatency = (performance.now() - started) / 1000;
        this.lastCount = words.length;
        this.setStatus(null);
        this.setActivity("answered");
        this.onSuggestions(query, words);
      }, 260 + Math.round(Math.random() * 160));
    }, this.delay);
  }
  /** Settings' Test: one pretend request. */
  test(done) {
    const provider = this.provider;
    if (provider === "apple" && APPLE_PROBLEM) return done({ error: APPLE_PROBLEM });
    if (needsKey(provider) && !this.hasKey(provider)) return done({ error: `Add an API key to use ${PROVIDERS[provider].title}.` });
    const started = performance.now();
    this.count(provider, (usage) => usage.sent++);
    this.setActivity("asking");
    setTimeout(() => {
      this.count(provider, (usage) => usage.answered++);
      this.lastLatency = (performance.now() - started) / 1000;
      this.lastCount = 3;
      this.setStatus(null);
      this.setActivity("answered");
      done({ took: this.lastLatency });
    }, 420);
  }
  count(provider, change) {
    for (const tally of [this.session, this.totals]) {
      tally[provider] ??= { sent: 0, answered: 0, tokensIn: 0, tokensOut: 0 };
      change(tally[provider]);
    }
    this.onUsage();
    this.onStatus();
  }
}

/** A browser has no on-device model. The app shows a line like this when Apple Intelligence cannot run. */
export const APPLE_PROBLEM = null;
