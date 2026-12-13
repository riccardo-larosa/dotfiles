# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# Oh My Zsh
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="powerlevel10k/powerlevel10k"
plugins=(git zsh-autosuggestions zsh-syntax-highlighting virtualenv)
source $ZSH/oh-my-zsh.sh

# Editor
# --wait makes git and sudo -e wait until you close the file in VS Code.
export EDITOR="code --wait"

# Source shared dotfiles
[ -f ~/.aliases ] && source ~/.aliases
[ -f ~/.functions ] && source ~/.functions

# Powerlevel10k config
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# nvm (lazy-loaded for fast shell startup)
export NVM_DIR="$HOME/.nvm"
# Put the default node bin on PATH, so global npm binaries work before nvm loads.
# The default alias can be "22", "v24.22.2" or "24.22.2". The glob picks the
# newest installed folder that matches. If no folder matches, PATH stays as is.
() {
  [[ -s "$NVM_DIR/alias/default" ]] || return 0
  local def=$(<"$NVM_DIR/alias/default")
  local -a dirs=("$NVM_DIR"/versions/node/v${def#v}(|.*)(N/n))
  (( $#dirs )) && path=("$dirs[-1]/bin" $path)
}
nvm() {
  unset -f nvm node npm npx pnpm
  [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
  [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"
  nvm "$@"
}
# The nvm stub above removes all four wrappers, so they do not unset themselves.
node() { nvm use default >/dev/null 2>&1; node "$@"; }
npm() { nvm use default >/dev/null 2>&1; npm "$@"; }
npx() { nvm use default >/dev/null 2>&1; npx "$@"; }
pnpm() { nvm use default >/dev/null 2>&1; pnpm "$@"; }

# PATH additions
export PATH=$PATH:/Applications/Cursor.app/Contents/Resources/app/bin

# uv (Python package manager, from Homebrew)
if (( $+commands[uv] )); then
  eval "$(uv generate-shell-completion zsh)"
fi

# Antigravity IDE, only on machines that have it. The if form keeps the exit
# status of .zshrc at 0, so the first prompt shows no error.
if [[ -d "$HOME/.antigravity-ide/antigravity-ide/bin" ]]; then
  export PATH="$HOME/.antigravity-ide/antigravity-ide/bin:$PATH"
fi
