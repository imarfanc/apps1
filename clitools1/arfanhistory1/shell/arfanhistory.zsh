# Up Arrow history picker. Source this from an interactive zsh, after anything else that binds Up Arrow.
# It reads zsh's own in-memory history and never runs a command: Enter only puts one on the prompt.

zmodload zsh/parameter
typeset -g ARFANHISTORY_BIN=${ARFANHISTORY_BIN:-${${(%):-%x}:A:h:h}/build/arfanhistory}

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
  id=$(print -rN -- "$BUFFER" "${(@kv)history}" 2>/dev/null | "$ARFANHISTORY_BIN" 2>/dev/null)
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
    print -n '\e[?2026l\e[?7h\e[?25h\e[0m' >/dev/tty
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
