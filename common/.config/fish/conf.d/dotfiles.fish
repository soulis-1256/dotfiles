# Fish loads shared settings before the machine's own config.fish.

# Pick up a newly granted Docker membership before the next login.
if status is-interactive; and not contains -- docker (id -Gn); and contains -- docker (id -Gn (id -un))
    exec newgrp docker
end

fish_add_path $HOME/.grok/bin
fish_add_path $HOME/.local/bin

# Provide the invoking user's home to commands that expect sudo's SUDO_HOME.
alias sudo 'run0 --setenv=SUDO_HOME="$HOME"'

# bun
set --export BUN_INSTALL "$HOME/.bun"
set --export PATH $BUN_INSTALL/bin $PATH

# Disable Ctrl+Z job suspend at the TTY level
if status is-interactive
    stty susp undef 2>/dev/null
end

# Source machine-specific local overrides & secrets if present (untracked by Git)
if test -f ~/.config/fish/secrets.fish
    source ~/.config/fish/secrets.fish
end
