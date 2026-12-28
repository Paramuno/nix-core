# The floating bar covers the end of the pane's first line. A prompt drawn there (new shell, clear,
# Ctrl+L) moves down one line when the two would overlap, and follows resizes until a command runs.
typeset -g _zjbar_top=fresh # fresh: next prompt lands on the first line; drawn: it is there now

_zjbar_overlaps() {
  emulate -L zsh -o extendedglob -o promptsubst
  local first=${${(%%)${(e)PROMPT}}%%$'\n'*}
  first=${first//$'\e['[0-9;]#m/}
  (( ${(m)#first} + ZJ_BAR_WIDTH > COLUMNS ))
}
_zjbar_precmd() {
  if [[ $_zjbar_top == fresh ]]; then
    _zjbar_overlaps && print
    _zjbar_top=drawn
  else
    _zjbar_top=
  fi
}
_zjbar_preexec() { _zjbar_top= }
precmd_functions+=(_zjbar_precmd) # last: PROMPT is ready
preexec_functions+=(_zjbar_preexec)

_zjbar_redraw() {
  zle -I
  print -n '\e[H\e[2J'
  _zjbar_overlaps && print
  _zjbar_top=drawn
  zle -R
}
zle -N clear-screen _zjbar_redraw
clear() { command clear "$@"; _zjbar_top=fresh }
TRAPWINCH() {
  [[ $_zjbar_top == drawn ]] && zle && zle clear-screen
  return 0 # anything else interrupts a running loop
}
