# shellcheck shell=zsh
# aliases.zsh must look eza and gls up, not run them. It once ran `eza` to find out
# if it was installed. With an open pipe on stdin and no terminal (zsh -lic over
# SSH), eza waited for input and blocked the shell startup.

Describe 'aliases.zsh startup'
  setup() {
    TEST_DIR="$(mktemp -d)"
    mkdir -p "$TEST_DIR/bin"
    mkfifo "$TEST_DIR/open_pipe"
  }
  cleanup() { rm -rf "$TEST_DIR"; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  # The stub records that it ran, then waits for input like the real eza.
  stub() {
    printf '#!/bin/bash\ntouch "%s"\nread -r -t 8 _\n' "$TEST_DIR/$1.ran" > "$TEST_DIR/bin/$1"
    chmod +x "$TEST_DIR/bin/$1"
  }

  # `<>` keeps a writer open, so a read on stdin blocks and never sees EOF.
  load_aliases() {
    LOG_LEVEL=ERROR PATH="$TEST_DIR/bin:/usr/bin:/bin" \
      /usr/bin/perl -e 'alarm 5; exec @ARGV' /bin/zsh -f -c '
        source ./helpers_logging.zsh
        source ./zsh-setup-scripts/zsh/aliases.zsh
        alias ls' 0<>"$TEST_DIR/open_pipe"
  }

  It 'uses eza and does not run it'
    stub eza
    When call load_aliases
    The status should be success
    The output should include "ls='eza "
    The path "$TEST_DIR/eza.ran" should not be exist
  End

  It 'uses gls when eza is missing and does not run it'
    stub gls
    When call load_aliases
    The status should be success
    The output should include "ls='gls "
    The path "$TEST_DIR/gls.ran" should not be exist
  End
End
