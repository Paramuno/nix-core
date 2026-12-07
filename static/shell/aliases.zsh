# Document management
alias convert="libreoffice --headless --convert-to"

# Zellij
alias zj="zellij"
alias za="zellij attach -c"

# To call bare sidecar repository for .config as suggested here - https://gemini.google.com/app/6ea86f370e8df057
alias dotfiles='git --git-dir=$HOME/.dotfiles-linux/ --work-tree=$HOME'

# We use a full function also called adf
# To use lazygit to manage config
alias ldf='lazygit --git-dir=$HOME/.dotfiles-linux/ --work-tree=$HOME'

# Quicker nm-applet
alias wifi='nm-applet'
