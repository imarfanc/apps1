# Turns "@90 command" into a command zsh saved 90 seconds ago. Other lines stay as commands without a time.
/^@[0-9]+ / { ago = substr($1, 2); sub(/^@[0-9]+ /, ""); print ": " now - ago ":0;" $0; next }
{ print }
