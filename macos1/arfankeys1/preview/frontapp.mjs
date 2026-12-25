// The sample text box stands in for "the app in front". The app posts key events to macOS
// (SystemKeyOutput in Sources/Typing.swift); the preview interprets the same key codes and chords
// inside this box instead, and says so for anything only another app could act on.
import { appName, keyFor, nameFor, symbols, translate } from "./keys.mjs";

const KEYPAD = { 82: "0", 83: "1", 84: "2", 85: "3", 86: "4", 87: "5", 88: "6", 89: "7", 91: "8", 92: "9", 65: ".", 67: "*", 69: "+", 75: "/", 78: "-", 81: "=" };

export class SampleBox {
  constructor(textarea, notify) {
    this.box = textarea;
    this.notify = notify;
    this.capsLock = false;
    this.heldFlags = new Set();
    this.clipboard = "";
    this.undoStack = []; this.redoStack = [];
    this.anchor = null;
    this.onEdit = () => {};
  }

  // ─── KeyOutput ───
  post(stroke) {
    if (!stroke.down) return;
    const { code, flags } = stroke;
    if (flags.has("command") || flags.has("control")) return this.shortcut(code, flags);
    const box = this.box, shift = flags.has("shift"), option = flags.has("option");
    switch (code) {
      case 51: return option ? this.deleteTo(this.wordStart()) : this.backspace();
      case 117: return this.forwardDelete();
      case 36: case 76: return this.insert("\n");
      case 48: return this.insert("\t");
      case 49: return this.insert(" ");
      case 123: return this.move(option ? this.wordStart() : this.caret() - (this.hasSelection() && !shift ? 0 : 1), shift, "left");
      case 124: return this.move(option ? this.wordEnd() : this.caret(true) + (this.hasSelection() && !shift ? 0 : 1), shift, "right");
      case 126: return this.move(this.lineMove(-1), shift);
      case 125: return this.move(this.lineMove(1), shift);
      case 115: case 116: return this.move(0, shift);
      case 119: case 121: return this.move(box.value.length, shift);
      case 53: return this.notify("esc goes to the app in front. The sample box has nothing to cancel.");
      case 71: return this.notify("Clear (⌧) goes to the app in front. The sample box ignores it.");
    }
    if (KEYPAD[code] !== undefined) return this.insert(KEYPAD[code]);
    const typed = translate(code, shift, option, flags.has("capsLock"));
    if (typed) return this.insert(typed);
    const label = keyFor(code)?.label ?? nameFor(code) ?? `key ${code}`;
    this.notify(`In the app this sends ${symbols(flags)}${label} to the app in front. The sample box has no use for it.`);
  }

  type(text) {
    // A layout's "text" key types its text as is.
    this.insert(text);
  }

  open(app) { this.notify(`In the app this opens ${appName(app)}. The preview opens nothing.`); }
  openURL(url, app) { this.notify(`In the app this opens ${url.href} in ${app ? appName(app) : "the default browser"}. The preview opens nothing.`); }

  // ─── Shortcuts the box can act out ───
  shortcut(code, flags) {
    const name = nameFor(code) ?? "", chord = symbols(flags) + (keyFor(code)?.label || name.toUpperCase());
    const said = (what) => this.notify(`In the app this sends ${chord} to the app in front; here it ${what} in the sample box.`);
    const cmd = flags.has("command"), shift = flags.has("shift"), option = flags.has("option"), control = flags.has("control");
    const box = this.box;
    if (cmd && !control) {
      if (name === "a" && !shift && !option) { box.select(); this.anchor = null; return said("selects all"); }
      if (name === "c" && !shift && !option) { this.clipboard = this.selected(); return said("copies to a preview-only clipboard"); }
      if (name === "x" && !shift && !option) { this.clipboard = this.selected(); this.insert(""); return said("cuts to a preview-only clipboard"); }
      if (name === "v" && !shift && !option) { this.insert(this.clipboard); return said(this.clipboard ? "pastes the preview clipboard" : "pastes (the preview clipboard is empty)"); }
      if (name === "v" && shift && option) { this.insert(this.clipboard); return said("pastes the preview clipboard as plain text"); }
      if (name === "z" && !shift) { this.undo(); return said("undoes"); }
      if (name === "z" && shift) { this.redo(); return said("redoes"); }
      if (code === 51) { this.deleteTo(this.lineStart()); return said("deletes to the start of the line"); }
      if (code === 123) return this.move(this.lineStart(), shift);
      if (code === 124) return this.move(this.lineEnd(), shift);
      if (code === 126) return this.move(0, shift);
      if (code === 125) return this.move(box.value.length, shift);
    }
    if (control && !cmd && !option && !shift) {
      if (name === "a") return this.move(this.lineStart(), false);
      if (name === "e") return this.move(this.lineEnd(), false);
      if (name === "h") return this.backspace();
      if (name === "d") return this.forwardDelete();
    }
    this.notify(`In the app this sends ${chord} to the app in front. The preview has nothing to send it to.`);
  }

  // ─── Editing ───
  caret(end = false) { return end ? this.box.selectionEnd : this.box.selectionStart; }
  hasSelection() { return this.box.selectionStart !== this.box.selectionEnd; }
  selected() { return this.box.value.slice(this.box.selectionStart, this.box.selectionEnd); }
  textBeforeCursor() { return this.box.value.slice(0, this.box.selectionStart); }
  focus() { if (document.activeElement !== this.box) this.box.focus({ preventScroll: true }); }

  remember() {
    this.undoStack.push({ value: this.box.value, start: this.box.selectionStart, end: this.box.selectionEnd });
    if (this.undoStack.length > 200) this.undoStack.shift();
    this.redoStack = [];
  }
  restore(from, to) {
    const state = from.pop();
    if (!state) return;
    to.push({ value: this.box.value, start: this.box.selectionStart, end: this.box.selectionEnd });
    this.box.value = state.value;
    this.box.setSelectionRange(state.start, state.end);
    this.edited();
  }
  undo() { this.restore(this.undoStack, this.redoStack); }
  redo() { this.restore(this.redoStack, this.undoStack); }

  insert(text) {
    this.focus();
    this.remember();
    this.box.setRangeText(text, this.box.selectionStart, this.box.selectionEnd, "end");
    this.anchor = null;
    this.edited();
  }
  backspace() {
    if (this.hasSelection()) return this.insert("");
    const at = this.box.selectionStart;
    if (!at) return;
    const before = [...this.box.value.slice(0, at)];
    this.deleteTo(at - before.at(-1).length);
  }
  forwardDelete() {
    if (this.hasSelection()) return this.insert("");
    const at = this.box.selectionEnd, after = [...this.box.value.slice(at)];
    if (!after.length) return;
    this.focus(); this.remember();
    this.box.setRangeText("", at, at + after[0].length, "start");
    this.edited();
  }
  deleteTo(start) {
    const end = this.box.selectionEnd;
    if (start >= end && !this.hasSelection()) return;
    this.focus(); this.remember();
    this.box.setRangeText("", Math.min(start, this.box.selectionStart), end, "start");
    this.edited();
  }
  move(position, extend, direction) {
    this.focus();
    const box = this.box, length = box.value.length;
    position = Math.max(0, Math.min(length, position));
    if (extend) {
      if (this.anchor === null) this.anchor = direction === "left" || position < box.selectionStart ? box.selectionEnd : box.selectionStart;
      box.setSelectionRange(Math.min(this.anchor, position), Math.max(this.anchor, position), position < this.anchor ? "backward" : "forward");
    } else {
      this.anchor = null;
      box.setSelectionRange(position, position);
    }
    this.onEdit({ moved: true });
  }
  lineStart() { return this.box.value.lastIndexOf("\n", this.box.selectionStart - 1) + 1; }
  lineEnd() { const end = this.box.value.indexOf("\n", this.box.selectionEnd); return end < 0 ? this.box.value.length : end; }
  lineMove(step) {
    const value = this.box.value, at = this.box.selectionStart;
    const start = value.lastIndexOf("\n", at - 1) + 1, column = at - start;
    if (step < 0) {
      if (!start) return 0;
      const previous = value.lastIndexOf("\n", start - 2) + 1;
      return Math.min(previous + column, start - 1);
    }
    const end = value.indexOf("\n", at);
    if (end < 0) return value.length;
    const nextEnd = value.indexOf("\n", end + 1);
    return Math.min(end + 1 + column, nextEnd < 0 ? value.length : nextEnd);
  }
  wordStart() { const before = this.box.value.slice(0, this.box.selectionStart); return before.replace(/[\p{L}\p{N}']*[^\p{L}\p{N}']*$/u, "").length; }
  wordEnd() { const at = this.box.selectionEnd, after = this.box.value.slice(at); return at + (after.match(/^[^\p{L}\p{N}']*[\p{L}\p{N}']*/u)?.[0].length ?? 0); }
  edited() { this.onEdit({ moved: false }); }
}
