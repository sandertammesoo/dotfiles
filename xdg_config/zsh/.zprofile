#  A user-specific Zsh profile for interactive zsh(1) login shells, often used for 
#  exporting environment variables and running startup commands.
#
#  Setup user specific overriders for /etc/zprofile here. 
#  See zshbuiltins(1) and zshoptions(1) for more details.
log_trace "$(basename "${(%):-%x}")"

# Put the PATH order of .zshenv back. /etc/zprofile ran path_helper, which
# moved /usr/bin and the other /etc/paths directories to the front. Without
# this, `zsh -lc python3` runs /usr/bin/python3 and not the mise shim: a
# non-interactive login shell does not read .zshrc. The directories that only
# path_helper knows (/etc/paths.d) stay, after the .zshenv directories.
if (( ${+_zshenv_path} )); then
  path=("${_zshenv_path[@]}" "${path[@]}")
  path=("${(@u)path}")
  unset _zshenv_path
fi

# Use nvim as default editor if available
if command -v nvim &> /dev/null; then
    export_n_log EDITOR=nvim
    # Use nvim as manpager `:h Man`
    export_n_log MANPAGER='nvim +Man!'
else
    export_n_log EDITOR=vim
    # Don't clear the screen after quitting a manual page
    export_n_log MANPAGER="less -X"
fi
