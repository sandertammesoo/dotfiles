#!/usr/bin/env zsh
#
# Server profile steps for ./install-server: an always-on, headless Mac that
# you reach over SSH (Remote Login) and Tailscale.
#
# Each step is a function, is idempotent, and uses log_* for output. The
# file is named setup.sh, not install.sh, so the find in install-all does
# not see it, and not *.zsh, so get_zsh_files does not source it at shell
# start.
#
# Paths come from variables so the specs can point them at a temp dir.

: ${SERVER_SSHD_CONFIG_DIR:=/etc/ssh/sshd_config.d}
: ${SERVER_AUTHORIZED_KEYS:=$HOME/.ssh/authorized_keys}
: ${SERVER_BATTERY_LIMIT:=80}
: ${SERVER_LAUNCH_AGENTS_DIR:=$HOME/Library/LaunchAgents}
: ${SERVER_REX_LOG_DIR:=${XDG_STATE_HOME:-$HOME/.local/state}/rex}
SERVER_REX_LABEL="com.sandertammesoo.rex-server"
: ${SERVER_REX_OPEN_KEY:=$HOME/.ssh/rex_open_tunnel}
: ${SERVER_LOCALRC:=${XDG_CONFIG_HOME:-$HOME/.config}/.localrc}

# Sorts before macOS's 100-macos.conf. sshd keeps the first value it reads
# for a keyword, so this file wins any conflict.
SERVER_SSHD_CONFIG_NAME="050-server.conf"

# sudo resets PATH to secure_path, which has no /opt/homebrew/bin.
_server_sudo() {
  local bin="$(command -v "$1")"
  if [[ -z "$bin" ]]; then
    log_error "$1 not found on PATH"
    return 127
  fi
  shift
  sudo "$bin" "$@"
}

server_sshd_config_content() {
  print -r -- "# Managed by ~/projects/dotfiles/install-server — do not edit here.
# Key-only SSH login. Screen Sharing and sudo still use the account password.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no"
}

###############################################################################
# server_set_hostname NAME — ComputerName, HostName and LocalHostName.
# LocalHostName is the NAME.local Bonjour name.
###############################################################################
server_set_hostname() {
  local name="$1"
  if [[ -z "$name" ]]; then
    log_skip "No --hostname given; keeping '$(scutil --get LocalHostName 2>/dev/null)'."
    return 0
  fi
  if [[ ! "$name" =~ '^[A-Za-z0-9-]+$' ]]; then
    log_error "Hostname '$name' is not valid: use letters, digits and '-' only."
    return 1
  fi

  local key
  for key in ComputerName HostName LocalHostName; do
    if [[ "$(scutil --get "$key" 2>/dev/null)" == "$name" ]]; then
      log_verbose "$key is already '$name'"
    elif sudo scutil --set "$key" "$name"; then
      log_success "$key set to '$name'"
    else
      log_error "Could not set $key"
      return 1
    fi
  done
}

###############################################################################
# server_configure_power — never sleep, wake on network, panel off after 1 min.
###############################################################################
server_configure_power() {
  local -a settings=(sleep 0 disksleep 0 displaysleep 1 powernap 0 womp 1 tcpkeepalive 1)

  # MacBooks do not list autorestart: the battery bridges a power cut, and
  # Apple Silicon laptops boot when power returns after a full drain.
  if pmset -g cap 2>/dev/null | grep -qw autorestart; then
    settings+=(autorestart 1)
  fi

  if ! sudo pmset -a "${settings[@]}"; then
    log_error "pmset could not apply: ${settings[*]}"
    return 1
  fi
  # disablesleep also keeps the Mac awake with the lid closed.
  if ! sudo pmset -a disablesleep 1; then
    log_error "pmset could not apply disablesleep 1"
    return 1
  fi
  log_success "Power: no sleep, lid close ignored, display off after 1 min"
}

###############################################################################
# server_harden_sshd — key-only login through a drop-in sshd config.
#
# Refuses to run without an authorized key, because the result would lock
# out every SSH login. Validates with `sshd -T` and removes the drop-in
# again if the validation fails, before sshd restarts.
###############################################################################
server_harden_sshd() {
  local conf="${SERVER_SSHD_CONFIG_DIR}/${SERVER_SSHD_CONFIG_NAME}"
  local desired="$(server_sshd_config_content)"

  if ! grep -qE '^(ssh-|ecdsa-|sk-)' "$SERVER_AUTHORIZED_KEYS" 2>/dev/null; then
    log_error "No public key in ${SERVER_AUTHORIZED_KEYS}."
    log_error "Key-only login would lock you out. On your main Mac, run:"
    log_error "  ssh-copy-id ${USER}@$(scutil --get LocalHostName 2>/dev/null || hostname -s).local"
    return 1
  fi

  if [[ "$(sudo cat "$conf" 2>/dev/null)" == "$desired" ]]; then
    log_skip "sshd drop-in already current: $conf"
    return 0
  fi

  if ! print -r -- "$desired" | sudo tee "$conf" >/dev/null; then
    log_error "Could not write $conf"
    return 1
  fi

  local effective
  effective="$(sudo sshd -T 2>&1)"
  local expected
  for expected in "passwordauthentication no" "kbdinteractiveauthentication no" "permitrootlogin no"; do
    if ! print -r -- "$effective" | grep -qx "$expected"; then
      log_error "sshd -T does not show '$expected'. Removing $conf; sshd is not restarted."
      sudo rm -f "$conf"
      return 1
    fi
  done

  if sudo launchctl kickstart -k system/com.openssh.sshd; then
    log_success "sshd: key-only login active ($conf)"
    log_info "Open SSH sessions stay connected. Test a new one with: ssh -S none <host> true"
  else
    log_error "sshd restart failed. The drop-in is in place: $conf"
    return 1
  fi
}

###############################################################################
# server_start_root_service FORMULA — run a formula as a boot-time daemon.
###############################################################################
server_start_root_service() {
  setopt localoptions pipefail
  local formula="$1"
  if ! brew list --formula "$formula" &>/dev/null; then
    log_error "$formula is not installed; it is in brewfiles/server.Brewfile"
    return 1
  fi
  if _server_sudo brew services info "$formula" --json 2>/dev/null | grep -q '"running": *true'; then
    log_skip "$formula service already running as root"
    return 0
  fi
  if _server_sudo brew services start "$formula" 2>&1 | output_stream; then
    log_success "$formula service started as root (starts at boot)"
  else
    log_error "Could not start the $formula service"
    return 1
  fi
}

###############################################################################
# server_configure_tailscale — daemon at boot, then sign in once.
###############################################################################
server_configure_tailscale() {
  server_start_root_service tailscale || return 1

  # tailscaled needs a moment to create its socket after a first start.
  local i
  for i in {1..10}; do
    tailscale status &>/dev/null && break
    [[ "$(tailscale status 2>&1)" == *"Logged out"* ]] && break
    sleep 1
  done

  if tailscale status &>/dev/null; then
    log_success "Tailscale connected: $(tailscale ip -4 2>/dev/null | head -1)"
    return 0
  fi

  log_user "Tailscale is not signed in. Open the URL below on your main Mac to approve this machine."
  if _server_sudo tailscale up --timeout=5m; then
    log_success "Tailscale connected: $(tailscale ip -4 2>/dev/null | head -1)"
  else
    log_warn "Tailscale sign-in did not complete. Run 'sudo tailscale up' later."
    return 1
  fi
}

###############################################################################
# server_configure_battery — cap the charge, as the Mac is always on power.
###############################################################################
server_configure_battery() {
  setopt localoptions pipefail
  if ! pmset -g batt 2>/dev/null | grep -q InternalBattery; then
    log_skip "No internal battery; skipping the charge limit"
    return 0
  fi
  server_start_root_service batt || return 1

  local i
  for i in {1..10}; do
    _server_sudo batt status &>/dev/null && break
    sleep 1
  done

  if _server_sudo batt limit "$SERVER_BATTERY_LIMIT" 2>&1 | output_stream; then
    log_success "Battery charge limited to ${SERVER_BATTERY_LIMIT}%"
  else
    log_error "batt could not set the limit to ${SERVER_BATTERY_LIMIT}%"
    return 1
  fi
}

###############################################################################
# server_rex_plist_content REX_BIN — the LaunchAgent that keeps a Rex server
# running, so sessions survive a reboot, not only a dropped connection.
###############################################################################
server_rex_plist_content() {
  local rex_bin="$1"
  # launchd starts jobs with a minimal PATH and no LANG. Terminals that the
  # server opens run a login shell, which sets its own PATH.
  print -r -- "<?xml version=\"1.0\" encoding=\"UTF-8\"?>
<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">
<plist version=\"1.0\">
<dict>
  <key>Label</key>
  <string>${SERVER_REX_LABEL}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${rex_bin}</string>
    <string>server</string>
    <string>run</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>${HOME}/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin</string>
    <key>LANG</key>
    <string>en_US.UTF-8</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>${SERVER_REX_LOG_DIR}/server.log</string>
  <key>StandardErrorPath</key>
  <string>${SERVER_REX_LOG_DIR}/server.log</string>
</dict>
</plist>"
}

###############################################################################
# server_install_rex_agent — run `rex server run` from a LaunchAgent.
# `rex server install` supports only Linux and Windows, so macOS needs this.
#
# One socket: Rex's macOS default, ~/Library/Application Support/rex/server.sock,
# where the Rex app and the rex CLI look. launchd sets no XDG_RUNTIME_DIR,
# and .zshenv sets none on macOS.
###############################################################################
server_install_rex_agent() {
  local rex_bin="${SERVER_REX_BIN-$(command -v rex)}"
  if [[ -z "$rex_bin" || ! -x "$rex_bin" ]]; then
    log_skip "rex is not installed (cask rex-app); skipping the Rex server agent"
    return 0
  fi

  local plist="${SERVER_LAUNCH_AGENTS_DIR}/${SERVER_REX_LABEL}.plist"
  local content="$(server_rex_plist_content "$rex_bin")"
  local domain="gui/${UID}"

  mkdir -p "$SERVER_LAUNCH_AGENTS_DIR" "$SERVER_REX_LOG_DIR" || return 1

  # A reload restarts the server. Programs in its panes come back by Program
  # Resume, not as they were, so leave a current, loaded agent alone.
  if [[ -f "$plist" && "$(<"$plist")" == "$content" ]] \
    && launchctl print "${domain}/${SERVER_REX_LABEL}" &>/dev/null; then
    log_verbose "Rex server agent is current and loaded"
    return 0
  fi

  print -r -- "$content" > "$plist" || return 1

  # Over SSH with nobody logged in there is no GUI domain. launchd loads the
  # plist from ~/Library/LaunchAgents at the next GUI login.
  if ! launchctl print "$domain" &>/dev/null; then
    log_warn "No GUI session; the Rex server starts at the next login: ${plist}"
    return 0
  fi
  # bootout fails when the agent is not loaded; that is expected. It
  # finishes asynchronously, so try bootstrap once more after a second.
  launchctl bootout "${domain}/${SERVER_REX_LABEL}" &>/dev/null
  if ! launchctl bootstrap "$domain" "$plist" 2>/dev/null \
    && ! { sleep 1; launchctl bootstrap "$domain" "$plist"; }; then
    log_error "launchctl could not load ${plist}"
    return 1
  fi
  log_success "Rex server runs from launchd (${SERVER_REX_LABEL})"
}

# _server_localrc_get VAR — the value of `export VAR=...` in .localrc, the
# last one if there are several; empty without the file or the line.
_server_localrc_get() {
  [[ -f "$SERVER_LOCALRC" ]] || return 0
  sed -n "s/^export $1=//p" "$SERVER_LOCALRC" | tail -1
}

# _server_localrc_set VAR VALUE — make .localrc export VAR=VALUE. Replaces an
# old line for VAR and keeps every other line. .localrc is outside the
# public repo, so it can hold machine names.
_server_localrc_set() {
  local var="$1" value="$2"
  [[ "$(_server_localrc_get "$var")" == "$value" ]] && return 0
  mkdir -p "${SERVER_LOCALRC:h}" || return 1
  if [[ -f "$SERVER_LOCALRC" ]]; then
    local tmp="$(mktemp)" || return 1
    grep -v "^export ${var}=" "$SERVER_LOCALRC" > "$tmp"
    cat "$tmp" > "$SERVER_LOCALRC"
    rm -f "$tmp"
  fi
  print -r -- "export ${var}=${value}" >> "$SERVER_LOCALRC" || return 1
  log_success "${var}=${value} in ${SERVER_LOCALRC}"
}

# server_configure_pw_remote_login [HOST] — mark this Mac as a server for
# the staging-smoke skill of the Fractory home repo. HOST is the ssh host of
# this Mac as the main Mac names it (jupiter-ts). With PW_REMOTE_LOGIN_HOST
# set, check-login.mjs prints a remote-login command to run on the main
# Mac, and manual-login.mjs opens no window here. Without HOST, a value
# already in .localrc is kept.
server_configure_pw_remote_login() {
  local host="${1:-$(_server_localrc_get PW_REMOTE_LOGIN_HOST)}"
  if [[ -z "$host" ]]; then
    log_skip "No ssh host for this Mac; skipping PW_REMOTE_LOGIN_HOST (use --pw-remote-login-host HOST)"
    return 0
  fi
  _server_localrc_set PW_REMOTE_LOGIN_HOST "$host"
}

# server_rex_open_authorized_line PUBKEY — the authorized_keys line for the
# Mac of the Rex app. The key may only listen on 127.0.0.1 there (ssh -R)
# and runs nothing but `sleep 600`, which closes each tunnel after 10
# minutes. permitopen="127.0.0.1:1" blocks -L into that Mac:
# permitopen="none" makes sshd refuse the whole line.
server_rex_open_authorized_line() {
  print -r -- "restrict,port-forwarding,permitopen=\"127.0.0.1:1\",permitlisten=\"127.0.0.1:*\",command=\"sleep 600\" $1"
}

# server_configure_rex_open_tunnel [HOST] — let rex-open tunnel OAuth
# callbacks (aws login) to the Mac of the Rex app (xdg_config/rex/scripts/
# rex-open). HOST is that Mac's tailnet name. Without HOST, a host already
# in .localrc is kept. Makes the tunnel key, writes REX_OPEN_TUNNEL_HOST to
# .localrc (outside the public repo), and prints the line to add on HOST.
server_configure_rex_open_tunnel() {
  local host="${1:-$(_server_localrc_get REX_OPEN_TUNNEL_HOST)}"
  if [[ -z "$host" ]]; then
    log_skip "No Rex client host; skipping the rex-open tunnel (use --rex-open-host HOST)"
    return 0
  fi

  if [[ ! -f "$SERVER_REX_OPEN_KEY" ]]; then
    mkdir -p "${SERVER_REX_OPEN_KEY:h}" && chmod 700 "${SERVER_REX_OPEN_KEY:h}" || return 1
    ssh-keygen -q -t ed25519 -N "" -C "${HOST%%.*} rex-open tunnel" \
      -f "$SERVER_REX_OPEN_KEY" || return 1
    log_success "Made the rex-open tunnel key: ${SERVER_REX_OPEN_KEY}"
  fi

  _server_localrc_set REX_OPEN_TUNNEL_HOST "$host" || return 1

  # With the line in place, the forced `sleep 600` runs and the alarm ends
  # ssh (status 142). A refused key ends it at once with status 255.
  local rc
  perl -e 'alarm shift; exec @ARGV' 5 ssh -i "$SERVER_REX_OPEN_KEY" \
    -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=4 -n -T \
    "$host" &>/dev/null
  rc=$?
  if (( rc == 142 )); then
    log_success "${host} accepts the rex-open tunnel key"
    return 0
  fi
  log_warn "${host} does not accept the rex-open tunnel key yet. On ${host}, add this line to ~/.ssh/authorized_keys:"
  log_user "$(server_rex_open_authorized_line "$(<"${SERVER_REX_OPEN_KEY}.pub")")"
  log_warn "Then run install-server again to check it."
  return 1
}
