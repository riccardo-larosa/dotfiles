# Every zsh reads this file, also `zsh -c` from agents and herdr plugins.
# Those shells read no other startup file. Keep this file fast and silent.
typeset -U path PATH
[[ -d /opt/homebrew/bin ]] && path=(/opt/homebrew/bin /opt/homebrew/sbin $path)
path=("$HOME/.local/bin" $path)
# Machine-only settings, such as work paths, stay out of this public repo.
[[ -r ~/.zshenv.local ]] && source ~/.zshenv.local
