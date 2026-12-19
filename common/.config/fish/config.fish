if test -f /usr/share/cachyos-fish-config/cachyos-config.fish
    source /usr/share/cachyos-fish-config/cachyos-config.fish
end

# overwrite greeting
# potentially disabling fastfetch
#function fish_greeting
#    # smth smth
#end

# Pick up a newly granted Docker membership before the next login.
if status is-interactive; and not contains -- docker (id -Gn); and contains -- docker (id -Gn (id -un))
    exec newgrp docker
end


# >>> grok installer >>>
fish_add_path $HOME/.grok/bin
# <<< grok installer <<<


# User local bin in PATH
fish_add_path $HOME/.local/bin
fish_add_path $HOME/.spicetify

# Make run0 the default for sudo invocations
alias sudo="run0"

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

