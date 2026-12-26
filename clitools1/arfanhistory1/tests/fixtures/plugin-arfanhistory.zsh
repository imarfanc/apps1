# Up Arrow history picker. Source this from an interactive zsh, after anything else that binds Up Arrow.
# It reads zsh's own in-memory history and never runs a command: Enter only puts one on the prompt.

zmodload zsh/parameter zsh/datetime
autoload -Uz add-zsh-hook
typeset -g ARFANHISTORY_BIN=${ARFANHISTORY_BIN:-${${(%):-%x}:A:h:h}/build/arfanhistory}

# zsh gives commands saved without a time the moment it loaded the history file. Loading happens between the shell
# starting and the first prompt, so remember both and let the picker treat times in between as unknown. Commands
# numbered from that prompt on were run here, so their times are real.
if (( ! $+_arfanhistory_started )); then
  typeset -gi _arfanhistory_started=$(( EPOCHSECONDS - ${SECONDS%.*} - 1 )) _arfanhistory_loaded=0 _arfanhistory_live=0
  _arfanhistory_note_loaded() {
    _arfanhistory_loaded=$EPOCHSECONDS _arfanhistory_live=$HISTCMD
    add-zsh-hook -d precmd _arfanhistory_note_loaded
  }
  add-zsh-hook precmd _arfanhistory_note_loaded
fi

# Writes what the picker reads: times, the text at the prompt, then every command with its event number.
_arfanhistory_send() {
  builtin print -r -- $_arfanhistory_started $(( _arfanhistory_loaded ? _arfanhistory_loaded : EPOCHSECONDS )) ${_arfanhistory_live:-0}
  # In a subshell macOS reloads the time zone for every command, which takes seconds. These times don't depend on one.
  (export TZ=UTC0; builtin fc -l -t '%s' 1)
  builtin print -rN -- '' "$BUFFER" "${(@kv)history}"
}

_arfanhistory_up() {
  emulate -L zsh

  # Up still moves through a multi-line command, and still works if the picker isn't built.
  if [[ $CONTEXT != start || $BUFFER == *$'\n'* || ! -x $ARFANHISTORY_BIN ]]; then
    zle up-line-or-history
    return
  fi

  local terminal id code
  zle -R
  terminal=$(stty -g </dev/tty 2>/dev/null)
  # The text goes through a pipe, so commands never appear in a process list. Only an event number comes back.
  # Keep this substitution to one plain line: zsh parses its text again on every press, with the options and aliases
  # of the shell it runs in. By default those don't even allow comments.
  id=$(_arfanhistory_send 2>/dev/null | "$ARFANHISTORY_BIN" 2>/dev/null)
  code=$?

  if (( code == 0 )) && [[ $id == <-> ]] && (( $+history[$id] )); then
    BUFFER=$history[$id]
    CURSOR=$#BUFFER
  elif (( code == 2 )); then
    zle up-line-or-history
    return
  elif (( code > 2 )); then
    # The picker was killed and could not clean up after itself.
    [[ -n $terminal ]] && stty "$terminal" </dev/tty 2>/dev/null
    builtin print -n '\e[?2026l\e[?7h\e[?25h\e[0m' >/dev/tty
  fi
  zle reset-prompt
}

zle -N _arfanhistory_up
() {
  local keymap
  for keymap in emacs viins; do
    bindkey -M $keymap '^[[A' _arfanhistory_up
    bindkey -M $keymap '^[OA' _arfanhistory_up
  done
}
