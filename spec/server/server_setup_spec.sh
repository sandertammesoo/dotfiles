# shellcheck shell=zsh
# ShellSpec tests for the server profile steps (zsh-setup-scripts/server/setup.sh).
#
# The step that matters most is server_harden_sshd: a wrong drop-in locks
# every SSH login out of a headless machine. The tests drive it with stub
# sudo, sshd and launchctl commands on PATH and a temp sshd_config.d.

Describe 'server profile steps (server/setup.sh)'
  setup() {
    REPO_ROOT="$PWD"
    TEST_DIR="$(mktemp -d)"
    CALLS="${TEST_DIR}/calls"
    : > "$CALLS"

    export LOG_LEVEL="ERROR" LOG_ENABLED=true LOG_COLOR=never
    source "${REPO_ROOT}/helpers_logging.zsh"
    source "${REPO_ROOT}/helpers_misc.zsh"

    export SERVER_SSHD_CONFIG_DIR="${TEST_DIR}/sshd_config.d"
    export SERVER_AUTHORIZED_KEYS="${TEST_DIR}/authorized_keys"
    mkdir -p "$SERVER_SSHD_CONFIG_DIR"
    source "${REPO_ROOT}/zsh-setup-scripts/server/setup.sh"
    CONF="${SERVER_SSHD_CONFIG_DIR}/050-server.conf"

    # STUB_SSHD_T: what `sshd -T` prints. Default: the hardened values.
    export STUB_SSHD_T="${TEST_DIR}/sshd_t"
    printf 'passwordauthentication no\nkbdinteractiveauthentication no\npermitrootlogin no\n' > "$STUB_SSHD_T"

    local bin="${TEST_DIR}/bin"
    mkdir -p "$bin"
    printf '#!/bin/sh\nexec "$@"\n' > "$bin/sudo"
    printf '#!/bin/sh\ncat "%s"\n' "$STUB_SSHD_T" > "$bin/sshd"
    printf '#!/bin/sh\necho "launchctl $*" >> "%s"\n' "$CALLS" > "$bin/launchctl"
    printf '#!/bin/sh\necho "pmset $*" >> "%s"\n' "$CALLS" > "$bin/pmset"
    printf '#!/bin/sh\n[ "$1" = "--get" ] && echo old-name\necho "scutil $*" >> "%s"\n' "$CALLS" > "$bin/scutil"
    chmod +x "$bin"/*
    ORIG_PATH="$PATH"
    export PATH="${bin}:${PATH}"
    rehash
  }

  cleanup() {
    export PATH="$ORIG_PATH"
    rehash
    rm -rf "$TEST_DIR"
  }

  BeforeEach 'setup'
  AfterEach 'cleanup'

  Describe 'server_harden_sshd'
    It 'refuses without an authorized key, so it cannot lock you out'
      When call server_harden_sshd
      The status should be failure
      The stderr should include "No public key"
      The file "$CONF" should not be exist
      The contents of file "$CALLS" should not include "kickstart"
    End

    It 'writes the drop-in and restarts sshd when a key exists'
      echo "ssh-ed25519 AAAAdummy test@host" > "$SERVER_AUTHORIZED_KEYS"
      When call server_harden_sshd
      The status should be success
      The contents of file "$CONF" should include "PasswordAuthentication no"
      The contents of file "$CONF" should include "KbdInteractiveAuthentication no"
      The contents of file "$CALLS" should include "kickstart -k system/com.openssh.sshd"
    End

    It 'does not restart sshd when the drop-in is already current'
      echo "ssh-ed25519 AAAAdummy test@host" > "$SERVER_AUTHORIZED_KEYS"
      server_sshd_config_content > "$CONF"
      When call server_harden_sshd
      The status should be success
      The contents of file "$CALLS" should not include "kickstart"
    End

    It 'removes the drop-in and skips the restart when sshd -T disagrees'
      echo "ssh-ed25519 AAAAdummy test@host" > "$SERVER_AUTHORIZED_KEYS"
      printf 'passwordauthentication yes\nkbdinteractiveauthentication no\npermitrootlogin no\n' > "$STUB_SSHD_T"
      When call server_harden_sshd
      The status should be failure
      The stderr should include "passwordauthentication no"
      The file "$CONF" should not be exist
      The contents of file "$CALLS" should not include "kickstart"
    End
  End

  Describe 'server_set_hostname'
    It 'skips when no name is given'
      When call server_set_hostname ""
      The status should be success
      The contents of file "$CALLS" should not include "--set"
    End

    It 'rejects a name that is not a valid Bonjour name'
      When call server_set_hostname "my server"
      The status should be failure
      The stderr should include "not valid"
    End

    It 'sets all three names'
      When call server_set_hostname "jupiter"
      The status should be success
      The contents of file "$CALLS" should include "--set ComputerName jupiter"
      The contents of file "$CALLS" should include "--set HostName jupiter"
      The contents of file "$CALLS" should include "--set LocalHostName jupiter"
    End
  End

  Describe 'server_configure_power'
    It 'disables sleep and does not set autorestart on a MacBook'
      When call server_configure_power
      The status should be success
      The contents of file "$CALLS" should include "pmset -a sleep 0"
      The contents of file "$CALLS" should include "pmset -a disablesleep 1"
      The contents of file "$CALLS" should not include "autorestart"
    End
  End

  Describe 'server_configure_battery'
    It 'skips the charge limit without an internal battery'
      When call server_configure_battery
      The status should be success
      The contents of file "$CALLS" should not include "batt limit"
    End
  End

  Describe 'server_install_rex_agent'
    agent_setup() {
      export SERVER_LAUNCH_AGENTS_DIR="${TEST_DIR}/LaunchAgents"
      export SERVER_REX_LOG_DIR="${TEST_DIR}/rex-logs"
      PLIST="${SERVER_LAUNCH_AGENTS_DIR}/com.sandertammesoo.rex-server.plist"
      printf '#!/bin/sh\n' > "${TEST_DIR}/bin/rex"
      chmod +x "${TEST_DIR}/bin/rex"
      export SERVER_REX_BIN="${TEST_DIR}/bin/rex"
    }
    BeforeEach 'agent_setup'

    It 'skips without rex, and writes no agent'
      export SERVER_REX_BIN=""
      When call server_install_rex_agent
      The status should be success
      The file "$PLIST" should not be exist
      The contents of file "$CALLS" should not include "bootstrap"
    End

    It 'writes a valid plist that runs rex server run, and loads it'
      When call server_install_rex_agent
      The status should be success
      The contents of file "$PLIST" should include "<string>${SERVER_REX_BIN}</string>"
      The contents of file "$PLIST" should include "<string>run</string>"
      The contents of file "$PLIST" should not include "--extra-listen"
      The contents of file "$CALLS" should include "bootstrap gui/${UID} ${PLIST}"
      Assert /usr/bin/plutil -lint -s "$PLIST"
    End
  End

  Describe 'server_configure_rex_open_tunnel'
    tunnel_setup() {
      export SERVER_REX_OPEN_KEY="${TEST_DIR}/ssh/rex_open_tunnel"
      export SERVER_LOCALRC="${TEST_DIR}/config/.localrc"
      # STUB_SSH_RC: the status of the stub ssh. 142 = the host accepted the
      # key (the alarm ended the forced sleep); 255 = refused.
      export STUB_SSH_RC=255
      printf '#!/bin/sh\necho "ssh $*" >> "%s"\nexit $STUB_SSH_RC\n' "$CALLS" > "${TEST_DIR}/bin/ssh"
      chmod +x "${TEST_DIR}/bin/ssh"
      rehash
    }
    BeforeEach 'tunnel_setup'

    It 'skips without a host, and makes no key'
      When call server_configure_rex_open_tunnel ""
      The status should be success
      The file "$SERVER_REX_OPEN_KEY" should not be exist
      The file "$SERVER_LOCALRC" should not be exist
    End

    It 'makes the key, writes the host, and prints the restricted line when the host refuses'
      export LOG_LEVEL=INFO
      When call server_configure_rex_open_tunnel ares.example.ts.net
      The status should be failure
      The file "$SERVER_REX_OPEN_KEY" should be exist
      The contents of file "$SERVER_LOCALRC" should equal "export REX_OPEN_TUNNEL_HOST=ares.example.ts.net"
      The output should include "does not accept"
      The output should include 'restrict,port-forwarding,permitopen="127.0.0.1:1",permitlisten="127.0.0.1:*",command="sleep 600" ssh-ed25519 '
    End

    It 'replaces an old host and keeps the other lines of .localrc'
      mkdir -p "${SERVER_LOCALRC:h}"
      printf 'export FOO=1\nexport REX_OPEN_TUNNEL_HOST=old.example\n' > "$SERVER_LOCALRC"
      export STUB_SSH_RC=142
      When call server_configure_rex_open_tunnel new.example
      The status should be success
      The line 1 of contents of file "$SERVER_LOCALRC" should equal "export FOO=1"
      The line 2 of contents of file "$SERVER_LOCALRC" should equal "export REX_OPEN_TUNNEL_HOST=new.example"
      The lines of contents of file "$SERVER_LOCALRC" should equal 2
      The output should not include "restrict,"
    End

    It 'keeps the host in .localrc when none is given, and does not make a second key'
      mkdir -p "${SERVER_LOCALRC:h}" "${SERVER_REX_OPEN_KEY:h}"
      print -r -- "export REX_OPEN_TUNNEL_HOST=kept.example" > "$SERVER_LOCALRC"
      : > "$SERVER_REX_OPEN_KEY"; print -r -- "ssh-ed25519 AAAAtest old" > "${SERVER_REX_OPEN_KEY}.pub"
      export STUB_SSH_RC=142
      When call server_configure_rex_open_tunnel ""
      The status should be success
      The contents of file "$SERVER_LOCALRC" should equal "export REX_OPEN_TUNNEL_HOST=kept.example"
      The contents of file "${SERVER_REX_OPEN_KEY}.pub" should equal "ssh-ed25519 AAAAtest old"
      The contents of file "$CALLS" should include "kept.example"
    End
  End

  Describe 'server_configure_pw_remote_login'
    pw_setup() {
      export SERVER_LOCALRC="${TEST_DIR}/config/.localrc"
    }
    BeforeEach 'pw_setup'

    It 'skips without a host, and writes no .localrc'
      When call server_configure_pw_remote_login ""
      The status should be success
      The file "$SERVER_LOCALRC" should not be exist
    End

    It 'writes the host and keeps the other lines of .localrc'
      mkdir -p "${SERVER_LOCALRC:h}"
      printf 'export REX_OPEN_TUNNEL_HOST=ares.example\nexport PW_REMOTE_LOGIN_HOST=old-ts\n' > "$SERVER_LOCALRC"
      When call server_configure_pw_remote_login jupiter-ts
      The status should be success
      The line 1 of contents of file "$SERVER_LOCALRC" should equal "export REX_OPEN_TUNNEL_HOST=ares.example"
      The line 2 of contents of file "$SERVER_LOCALRC" should equal "export PW_REMOTE_LOGIN_HOST=jupiter-ts"
      The lines of contents of file "$SERVER_LOCALRC" should equal 2
    End

    It 'keeps the host in .localrc when none is given'
      mkdir -p "${SERVER_LOCALRC:h}"
      print -r -- "export PW_REMOTE_LOGIN_HOST=kept-ts" > "$SERVER_LOCALRC"
      When call server_configure_pw_remote_login ""
      The status should be success
      The contents of file "$SERVER_LOCALRC" should equal "export PW_REMOTE_LOGIN_HOST=kept-ts"
    End
  End
End
