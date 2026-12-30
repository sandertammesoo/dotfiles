# shellcheck shell=zsh
# A login shell reads /etc/zprofile after .zshenv. On macOS it runs path_helper,
# which puts the /etc/paths directories (/usr/bin, ...) before the directories
# that .zshenv added. A non-interactive login shell (`zsh -lc`) does not read
# .zshrc, so `python3` was /usr/bin/python3 and not the mise shim.
# .zprofile must put the .zshenv order back.
#
# These examples start the installed startup files. They are skipped if
# ~/.zshenv is not the file of this repo (dotbot did not run).

Describe 'PATH order in a login shell'
  ZSHENV="$SHELLSPEC_SPECDIR/../xdg_config/zsh/.zshenv"

  not_installed() { [[ ! "$HOME/.zshenv" -ef "$ZSHENV" ]]; }
  Skip if 'the zsh startup files of this repo are not installed' not_installed

  # Start zsh with a clean environment, as launchd or an IDE does.
  # $1: zsh flags, $2: command
  clean_zsh() {
    env -i HOME="$HOME" USER="$USER" LOG_LEVEL=ERROR \
      PATH=/usr/bin:/bin:/usr/sbin:/sbin \
      /usr/bin/perl -e 'alarm 20; exec @ARGV' /bin/zsh "$1" "$2" 2>/dev/null
  }

  # Print "before" if directory $1 comes before directory $2 in PATH.
  order_in() {
    clean_zsh "$1" "
      a=\${path[(i)$2]} b=\${path[(i)$3]}
      (( a <= \$#path && b <= \$#path && a < b )) && print before || print \"\$a \$b of \$#path\""
  }

  It 'puts the mise shims before /usr/bin with zsh -lc'
    When call order_in -lc '*/mise/shims' /usr/bin
    The output should equal 'before'
  End

  It 'puts Homebrew before /usr/bin with zsh -lc'
    When call order_in -lc /opt/homebrew/bin /usr/bin
    The output should equal 'before'
  End

  It 'gives zsh -lc the same order as zsh -c for the .zshenv directories'
    zshenv_dirs() { clean_zsh "$1" 'print -l $path' | grep -E 'mise/shims|cargo/bin|\.local/bin|homebrew/bin|^/usr/bin$'; }
    login_matches_plain() { [[ "$(zshenv_dirs -lc)" == "$(zshenv_dirs -c)" ]]; }
    When call login_matches_plain
    The status should be success
  End

  It 'keeps each directory that path_helper adds'
    missing_dirs() {
      local login_path dir
      login_path=":$(clean_zsh -lc 'print -r -- $PATH'):"
      eval "$(PATH='' /usr/libexec/path_helper -s | sed 's/^PATH=/helper_path=/; s/export PATH;//')"
      for dir in ${(s.:.)helper_path}; do
        [[ "$login_path" == *":$dir:"* ]] || print -r -- "$dir"
      done
    }
    When call missing_dirs
    The output should equal ''
  End
End
