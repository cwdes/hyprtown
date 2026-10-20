# The Workshop's terminal (terminal.py, DECISIONS 274): the owner's own shell in the building's tmux session,
# run as `bash --rcfile <this file> -i`. It reads the owner's ~/.bashrc as any terminal does, then opens Claude Code's
# agent view as a job of this shell (`set -m`: job control while this file runs), so Ctrl+Z gives the shell and `fg`
# brings the view back; quitting the view leaves the shell. Fixed text, read from the server's own checkout: nothing
# writes it at run time.
[ -f ~/.bashrc ] && . ~/.bashrc
set -m
claude agents
