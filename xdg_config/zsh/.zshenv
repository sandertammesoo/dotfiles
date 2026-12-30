# A user-specific configuration file that is sourced for every Zsh shell,
# regardless of whether it is interactive or a login shell.
# .zshenv is always sourced.
# It is loaded after /etc/zshenv and before /etc/zprofile.
#
# Used for environment variables and minimal setup. Overrides /etc/zshenv.
# Most general ${ENV_VAR} variables should be saved here.

# Helper functions for printing loging info in to the terminal

# Skip loading helpers_logging in test environments
# Check for ShellSpec environment by looking for SHELLSPEC_* variables or spec file patterns
if [[ -z "$SHELLSPEC_SPECDIR" && -z "$SHELLSPEC_ROOT" && ! "$0" =~ "shellspec" ]]; then

  # Minimum severity level for logging (messages below this are ignored)
  typeset -gx LOG_LEVEL="${LOG_LEVEL:-WARN}"  # Options: TRACE, VERBOSE, DEBUG, INFO, WARN, ERROR, FATAL

  # Color output control
  typeset -gx LOG_COLOR="${LOG_COLOR:-always}"        # Options: auto, always, never

  # Debug mode toggle - controls whether logging is active
  # false = Only ERROR and FATAL messages are logged (production default)
  # true  = All messages at or above LOG_LEVEL are logged (debug mode)
  typeset -gx LOG_ENABLED="${LOG_ENABLED:-true}"

  # Load logging helper functions
  autoload -Uz throw catch

  source "$HOME/projects/dotfiles/helpers.zsh"

  # Detect if running in an SSH session
  if [[ -n "$SSH_CLIENT" || -n "$SSH_TTY" ]] || [[ "$(ps -o comm= -p $PPID)" == *sshd* ]]; then
    export_n_log IS_SSH="true"
  else
    export_n_log IS_SSH="false"
  fi

  # XDG Base Directory Specification
  # https://specifications.freedesktop.org/basedir-spec/latest/
  export_n_log CONFIG_DIR=".config"
  export_n_log DATA_DIR=".local/share"  
  export_n_log CACHE_DIR=".cache"       
  export_n_log STATE_DIR=".local/state"
  export_n_log BIN_DIR=".local/bin"

  export_n_log XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/$CONFIG_DIR}"
  export_n_log XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/$DATA_DIR}"
  export_n_log XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/$CACHE_DIR}"
  export_n_log XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/$STATE_DIR}"
  # No XDG_RUNTIME_DIR on macOS. The spec wants a private per-user dir, and
  # macOS has none: the old fallback /tmp is shared, and it sent the rex CLI to
  # /tmp/rex while Rex.app listens in ~/Library/Application Support/rex.
  # Unset /tmp inherited from a process that started before this change.
  # On Linux, systemd-logind sets it to /run/user/$UID.
  if [[ "$OSTYPE" == darwin* && "${XDG_RUNTIME_DIR:-}" == "/tmp" ]]; then
    unset XDG_RUNTIME_DIR
  fi
  export_n_log XDG_BIN_HOME="${XDG_BIN_HOME:-$HOME/$BIN_DIR}"


  # Set Zsh-specific environment variables
  export_n_log ZDOTDIR="$XDG_CONFIG_HOME/.zsh"
  export_n_log ZSH="$XDG_CONFIG_HOME/.dotfiles/zsh-setup-scripts"

  # XDG-compliant application configurations
  export_n_log LESSHISTFILE="$XDG_STATE_HOME/less/history"
  export_n_log HISTFILE="$XDG_STATE_HOME/zsh/history"
  export_n_log CARGO_HOME="$XDG_DATA_HOME/cargo"
  export_n_log RUSTUP_HOME="$XDG_DATA_HOME/rustup"
  export_n_log NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"
  export_n_log NPM_CONFIG_CACHE="$XDG_CACHE_HOME/npm"
  export_n_log DOCKER_CONFIG="$XDG_CONFIG_HOME/docker"
  export_n_log MISE_CACHE_DIR="$XDG_CACHE_HOME/mise"  # macOS default is ~/Library/Caches/mise
  export_n_log COMPOSER_HOME="$XDG_DATA_HOME/composer"
  export_n_log COMPOSER_CACHE_DIR="$XDG_CACHE_HOME/composer"
  export_n_log CODEX_HOME="$XDG_DATA_HOME/codex"
  export_n_log COPILOT_HOME="$XDG_DATA_HOME/copilot"
  export_n_log GEMINI_CLI_HOME="$XDG_DATA_HOME/gemini"  # parent dir: the CLI adds .gemini/
  export_n_log ANSIBLE_HOME="$XDG_DATA_HOME/ansible"
  export_n_log ANSIBLE_SSH_CONTROL_PATH_DIR="$XDG_CACHE_HOME/ansible/cp"  # ignores ANSIBLE_HOME
  export_n_log SHIV_ROOT="$XDG_CACHE_HOME/shiv"
  export_n_log JEV_DATA="$XDG_STATE_HOME/jev"
  export_n_log DUCKDB_HISTORY="$XDG_STATE_HOME/duckdb/history"
  export_n_log MPLCONFIGDIR="$XDG_CONFIG_HOME/matplotlib"  # matplotlib ignores XDG on macOS
  export_n_log BUNDLE_USER_CONFIG="$XDG_CONFIG_HOME/bundle/config"
  export_n_log BUNDLE_USER_CACHE="$XDG_CACHE_HOME/bundle"
  export_n_log BUNDLE_USER_PLUGIN="$XDG_DATA_HOME/bundle/plugin"
  # Terminal.app session restore. /etc/zshrc_Apple_Terminal overwrites
  # SHELL_SESSION_DIR with ${ZDOTDIR:-$HOME}/.zsh_sessions, so the directory
  # cannot move. Atuin keeps the history, so turn the feature off.
  export_n_log SHELL_SESSIONS_DISABLE="1"

  # Add directories to PATH (ensure no duplicates)
  paths=(
    # Homebrew: first, so it ranks below every entry after it. Interactive
    # shells prepend it again with `brew shellenv` (homebrew/env.zsh). ssh
    # runs commands in a non-interactive zsh, which reads only this file:
    # without it, `rex -S ssh://HOST` finds no rex on HOST.
    "/opt/homebrew/bin"
    "$ZSH/bin"
    "/usr/local/sbin"
    "/usr/local/bin"
    "./bin"
    "$HOME/.local/bin"
    "$CARGO_HOME/bin"
    # mise shims: fallback for non-interactive shells and for `command -v`
    # guards in env modules; interactive shells get real paths from
    # `mise activate` at first prompt (see zsh-setup-scripts/mise/env.zsh)
    "$XDG_DATA_HOME/mise/shims"
  )
  for p in $paths; do
    add_to PATH "$p"
  done

  # A login shell reads /etc/zprofile next. On macOS it runs path_helper,
  # which puts /usr/bin and the other /etc/paths directories before the
  # directories above. Keep this order so that .zprofile can put it back.
  if [[ -o login ]]; then
    typeset -ga _zshenv_path=("${path[@]}")
  fi

  # Add directories to MANPATH (ensure no duplicates)
  manpaths=(
    "/usr/local/git/man"
    "/usr/local/mysql/man"
    "/usr/local/man"
  )
  for mp in $manpaths; do
    add_to MANPATH "$mp"
  done

  # Load fpath settings early for functions and completions
  if ! try_source "$ZSH/zsh/fpath.zsh" error; then
      log_fatal "Failed to load fpath settings"
      return 1
  fi

fi
