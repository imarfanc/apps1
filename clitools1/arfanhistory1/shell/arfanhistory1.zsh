# Up Arrow history picker. Source this from an interactive zsh, after anything else that binds Up Arrow.
# It reads zsh's own in-memory history. Tab puts a command on the prompt, and Enter also runs it, the way zsh runs any
# typed line. Nothing the picker prints is ever run: it names an action and an event number, and zsh looks up the rest.

zmodload zsh/parameter zsh/datetime
autoload -Uz add-zsh-hook
# ARFANHISTORY_BIN is the name from before the rename.
typeset -g ARFANHISTORY1_BIN=${ARFANHISTORY1_BIN:-${ARFANHISTORY_BIN:-${${(%):-%x}:A:h:h}/build/arfanhistory1}}

# zsh gives commands saved without a time the moment it loaded the history file. Loading happens between the shell
# starting and the first prompt, so remember both and let the picker treat times in between as unknown. Commands
# numbered from that prompt on were run here, so their times are real.
if (( ! $+_arfanhistory1_started )); then
  if (( ${_arfanhistory_loaded:-0} )); then
    # This shell already had the plugin under its old name.
    typeset -gi _arfanhistory1_started=$_arfanhistory_started _arfanhistory1_loaded=$_arfanhistory_loaded
    typeset -gi _arfanhistory1_live=${_arfanhistory_live:-0}
  else
    typeset -gi _arfanhistory1_started=$(( EPOCHSECONDS - ${SECONDS%.*} - 1 )) _arfanhistory1_loaded=0 _arfanhistory1_live=0
    _arfanhistory1_note_loaded() {
      _arfanhistory1_loaded=$EPOCHSECONDS _arfanhistory1_live=$HISTCMD
      add-zsh-hook -d precmd _arfanhistory1_note_loaded
    }
    add-zsh-hook precmd _arfanhistory1_note_loaded
  fi
fi

# Writes what the picker reads: times, the filter to start with, then every command with its event number.
_arfanhistory1_send() {
  builtin print -r -- $_arfanhistory1_started $(( _arfanhistory1_loaded ? _arfanhistory1_loaded : EPOCHSECONDS )) $_arfanhistory1_live
  # In a subshell macOS reloads the time zone for every command, which takes seconds. These times don't depend on one.
  (export TZ=UTC0; builtin fc -l -t '%s' 1)
  builtin print -rN -- '' "$1" "${(@kv)history}"
}

# Replaces the history in memory with a file ($1) of a known number of commands ($2). Fails if there are none.
_arfanhistory1_reload() {
  local -i size=$HISTSIZE kept=$2
  (( kept > 0 )) || return
  # zsh keeps the newest command here, and it ends up as the oldest one. Some options drop it, but usually it has to be
  # pushed out.
  HISTSIZE=0
  HISTSIZE=$(( size + 2 ))
  builtin fc -R "$1"
  if (( $#history > kept )); then HISTSIZE=$kept; fi
  HISTSIZE=$size
}

# Deletes every copy of a command from the history file and this shell. REPLY says what really happened, starting
# with ! when something is left to know about. zsh has no command for this, so:
# 1. copy the history in memory to a private file, and delete the command from the copy
# 2. rehearse loading the copy in a subshell, and go on only if every other command survives
# 3. delete from the history file, adding what this shell had yet to save, since a reload marks it all as saved
# 4. load the copy
_arfanhistory1_delete() {
  local command=$1 extended=$2 folder='' files='' problem='' fits=''
  local -a before want now ids
  local -i copies live=0 from_file=0 left=0 index code
  before=("${(@v)history}")
  ids=(${(k)history})
  want=("${(@)before:#${(b)command}}")
  copies=$(( $#before - $#want ))

  folder=$(command mktemp -d "${TMPDIR:-/tmp}/arfanhistory1.XXXXXXXX" 2>/dev/null)
  if [[ -z $folder ]]; then REPLY='!not deleted: no temporary folder'; return; fi
  {
    (
      unset HISTORY_IGNORE HISTFILE
      SAVEHIST=1000000000
      setopt extended_history no_share_history no_hist_save_no_dups no_hist_expire_dups_first
      builtin fc -W "$folder/memory"
    ) 2>/dev/null
    # Both numbers are printed: copies deleted, commands left.
    files=$(builtin print -rn -- "$command" | "$ARFANHISTORY1_BIN" --delete-from "$folder/memory" 2>/dev/null)
    if (( $? == 0 )); then
      left=${files#* }
      # A command starting with a space can linger as the newest one until the next command. zsh won't write it out.
      fits=$(_arfanhistory1_rehearse "$folder/memory" $left 2>/dev/null)
    fi

    if [[ -n ${HISTFILE:-} ]]; then
      if [[ -n $fits ]] && (( ${SAVEHIST:-0} > 0 )); then
        # In a subshell, so this shell still knows they are unsaved if the next step fails.
        (
          if [[ $extended == on ]]; then setopt extended_history; else unsetopt extended_history; fi
          builtin fc -AI "$folder/unsaved"
        ) 2>/dev/null
      fi
      files=$(builtin print -rn -- "$command" | "$ARFANHISTORY1_BIN" --delete-from "$HISTFILE" "$folder/unsaved" 2>/dev/null)
      code=$?
      if (( code == 3 )); then problem='the history file is busy'; elif (( code )); then problem="the history file can't be changed"; fi
      if [[ -n $problem ]]; then REPLY="!not deleted: $problem"; return; fi
      from_file=${files%% *}
    fi

    if [[ -n $fits ]]; then
      if (( _arfanhistory1_live )); then
        for (( index = 1; index <= $#ids; index++ )); do
          (( ids[index] < _arfanhistory1_live )) && break
          if [[ $before[index] != "$command" && ! ( $fits == lingering && index -eq 1 ) ]]; then live+=1; fi
        done
      fi
      _arfanhistory1_reload "$folder/memory" $left
      now=("${(@v)history}")
      if [[ ${now[(Ie)$command]} -ne 0 ]]; then fits=''; fi
      if (( _arfanhistory1_live )); then
        ids=(${(k)history})
        _arfanhistory1_live=$(( live ? ids[live] : HISTCMD ))
      fi
    fi
  } always {
    command rm -rf -- "$folder"
  }

  if [[ -z $fits ]]; then
    REPLY="!deleted from the history file ($from_file), but this shell keeps it until it closes"
    if [[ -z ${HISTFILE:-} ]]; then REPLY="!not deleted: zsh can't drop it from this shell"; fi
  elif [[ -z ${HISTFILE:-} ]]; then
    REPLY="deleted from this shell ($copies). no history file is in use"
  elif (( from_file )); then
    REPLY="deleted from this shell ($copies) and the history file ($from_file)"
  else
    REPLY="deleted from this shell ($copies). it was not in the history file"
  fi
}

# Runs in a subshell, with `want` and `before` from the caller. Prints how the reloaded history compares, or nothing.
_arfanhistory1_rehearse() {
  unset HISTFILE
  _arfanhistory1_reload "$1" $2 || return
  now=("${(@v)history}")
  if [[ "${(pj:\0:)now}" == "${(pj:\0:)want}" ]]; then
    builtin print exact
  elif [[ $before[1] == ' '* && "${(pj:\0:)now}" == "${(pj:\0:)want[2,-1]}" ]]; then
    builtin print lingering
  fi
}

_arfanhistory1_up() {
  # Whether zsh saves times in its file, read before the line below resets options for this function.
  local extended=${options[extendedhistory]}
  if [[ ${options[sharehistory]} == on ]]; then extended=on; fi
  emulate -L zsh

  # Up still moves through a multi-line command, and still works if the picker isn't built.
  if [[ $CONTEXT != start || $BUFFER == *$'\n'* || ! -x $ARFANHISTORY1_BIN ]]; then
    zle up-line-or-history
    return
  fi

  local terminal reply code action='' id='' query=$BUFFER notice='' REPLY=''
  local -a lines
  local -i row=0
  zle -R
  terminal=$(stty -g </dev/tty 2>/dev/null)
  while true; do
    # Keep substitutions to one plain line: zsh parses their text again on every press, with the options and aliases
    # of the shell it runs in. By default those don't even allow comments.
    # The text goes through a pipe, so commands never appear in a process list. Only event numbers come back.
    # If the window closes, this subshell would save the history as well as the shell itself. Without HISTFILE it can't.
    reply=$(unset HISTFILE; _arfanhistory1_send "$query" 2>/dev/null | ARFANHISTORY1_RUN=1 ARFANHISTORY1_DELETE=1 ARFANHISTORY1_ROW=$row ARFANHISTORY1_NOTICE=$notice "$ARFANHISTORY1_BIN" 2>/dev/null)
    code=$?
    if (( code != 3 )); then break; fi

    # Ctrl+D, confirmed. The reply is the event number, the row and the filter, to open the picker again as it was.
    lines=("${(@f)reply}")
    row=${lines[2]:-0}
    query=${lines[3]:-}
    if [[ $lines[1] == <-> ]] && (( $+history[$lines[1]] )); then
      # Ctrl+C must not stop this halfway.
      setopt local_traps
      trap '' INT QUIT
      _arfanhistory1_delete "$history[$lines[1]]" $extended
      trap - INT QUIT
      notice=$REPLY
    else
      notice='!not deleted: it is no longer in the history'
    fi
  done

  if (( code == 0 )); then
    # Exactly "edit" or "run" and the number of a command that is still there. Anything else leaves the prompt alone.
    if [[ $reply == (edit|run)' '<-> ]] && (( $+history[${reply#* }] )); then
      action=${reply%% *}
      id=${reply#* }
      BUFFER=$history[$id]
      CURSOR=$#BUFFER
    fi
  elif (( code == 2 )); then
    if [[ -n $notice ]]; then builtin print -n '\e[?25h' >/dev/tty; fi
    zle up-line-or-history
    return
  elif (( code > 2 )); then
    # The picker was killed and could not clean up after itself.
    [[ -n $terminal ]] && stty "$terminal" </dev/tty 2>/dev/null
    builtin print -n '\e[?2026l\e[?7h\e[?25h\e[0m' >/dev/tty
  fi
  zle reset-prompt
  # By name, so widgets wrapped around accept-line see this line like any other.
  if [[ $action == run ]]; then zle accept-line; fi
}

zle -N _arfanhistory1_up
() {
  local keymap
  for keymap in emacs viins; do
    bindkey -M $keymap '^[[A' _arfanhistory1_up
    bindkey -M $keymap '^[OA' _arfanhistory1_up
  done
}
