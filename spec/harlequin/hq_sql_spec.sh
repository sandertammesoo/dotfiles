# shellcheck shell=zsh
# ShellSpec tests for the hq-sql IAM login.
#
# Each test drives the real script with stub `aws`, `curl`, `dig`, `nc` and
# `hsql` commands on PATH, because the properties that matter are end-to-end:
# which user and token reach the profile, which host the token is signed
# for, and what is left on disk.
#
# Every invented secret below must contain the word "dummy". The repo's
# .gitleaks.toml allowlists spec/ only for secrets matching that pattern
# list, so a fixture named otherwise can block a commit.
#
# See docs/adr/0004-hq-sql-iam-login.md.

Describe 'hq-sql IAM login'
  HQ_SQL_SOURCE="xdg_config/harlequin/scripts/hq-sql"

  setup() {
    REPO_ROOT="$PWD"
    HQ_SQL="${REPO_ROOT}/${HQ_SQL_SOURCE}"
    TEST_DIR="$(mktemp -d)"

    export STUB_STATE="${TEST_DIR}/state"
    mkdir -p "$STUB_STATE"

    # A private cache, temp dir and XDG tree, so no test touches real files.
    export HQ_SQL_CACHE_DIR="${TEST_DIR}/cache"
    export TMPDIR="${TEST_DIR}/tmp"
    mkdir -p "$TMPDIR"
    export XDG_CONFIG_HOME="${TEST_DIR}/xdg"
    mkdir -p "${XDG_CONFIG_HOME}/harlequin"
    # hq-sql and the stubs run under `env zsh`, which reads $ZDOTDIR/.zshenv.
    # An empty ZDOTDIR keeps the real shell configuration out of the tests.
    export ZDOTDIR="${TEST_DIR}/zdotdir"
    mkdir -p "$ZDOTDIR"
    printf 'default_profile = "none"\n' > "${XDG_CONFIG_HOME}/harlequin/config.toml"

    unset HQ_SQL_DEBUG STAGE_AWS_REGION
    export STUB_AWS_MODE="ok"
    export STUB_HSQL_MODE="ok"
    export STUB_NC_EXIT=0

    make_stubs
    export PATH="${TEST_DIR}/bin:${PATH}"
  }

  cleanup() {
    rm -rf "$TEST_DIR"
  }

  Before 'setup'
  After 'cleanup'

  make_stubs() {
    local bin="${TEST_DIR}/bin"
    mkdir -p "$bin"

    cat > "${bin}/aws" <<'STUB'
#!/usr/bin/env zsh
print -r -- "$*" >> "$STUB_STATE/aws_calls"
case "${STUB_AWS_MODE:-ok}" in
    expired)
        print -u2 "aws: [ERROR]: Your session has expired. Please reauthenticate using 'aws login'."
        exit 255
        ;;
esac
case "$1 $2" in
    "sts get-caller-identity")
        if [[ "${STUB_AWS_MODE:-ok}" == "role" ]]; then
            print -r -- "arn:aws:sts::123456789012:assumed-role/dev/dummy"
        else
            print -r -- "arn:aws:iam::123456789012:user/dummy.user"
        fi
        ;;
    "rds describe-db-instances")
        print -r -- "${4}.dummy.eu-central-1.rds.amazonaws.com	3306"
        ;;
    "rds generate-db-auth-token")
        print -r -- "dummy-token?X-Amz-Signature=abc&X-Amz-Expires=900"
        ;;
esac
STUB

    cat > "${bin}/curl" <<'STUB'
#!/usr/bin/env zsh
print -r -- "$*" >> "$STUB_STATE/curl_calls"
out="" prev=""
for a in "$@"; do
    [[ "$prev" == "-o" ]] && out="$a"
    prev="$a"
done
print -r -- "-----BEGIN CERTIFICATE-----dummy-----END CERTIFICATE-----" > "$out"
STUB

    cat > "${bin}/dig" <<'STUB'
#!/usr/bin/env zsh
# MagicDNS answers with the private address inside the VPC.
print -r -- "10.20.30.40"
STUB

    cat > "${bin}/nc" <<'STUB'
#!/usr/bin/env zsh
exit "${STUB_NC_EXIT:-0}"
STUB

    cat > "${bin}/hsql" <<'STUB'
#!/usr/bin/env zsh
print -r -- "$*" >> "$STUB_STATE/hsql_args"
cfg="" prev=""
for a in "$@"; do
    [[ "$prev" == "--config-path" ]] && cfg="$a"
    prev="$a"
done
print -r -- "$cfg" > "$STUB_STATE/last_config_path"
[[ -n "$cfg" ]] && cp "$cfg" "$STUB_STATE/last_config"
case "${STUB_HSQL_MODE:-ok}" in
    denied)
        print -u2 "hsql: error: 1045 (28000): Access denied for user 'dummy.user'@'10.0.0.1' (using password: YES)"
        exit 1
        ;;
    sqlerror)
        print -u2 "ERROR 1064 (42000): You have an error in your SQL syntax"
        exit 1
        ;;
esac
print -r -- "query-ok"
STUB

    cp "${bin}/hsql" "${bin}/harlequin"
    chmod +x "${bin}"/*
  }

  # --- helpers ---------------------------------------------------------

  hq() { "$HQ_SQL" "$@"; }

  run_query() { "$HQ_SQL" "$@" -c "SELECT 1" > /dev/null 2>&1; }

  profile_has() { grep -cF -- "$1" "$STUB_STATE/last_config"; }

  count_lines() {
    if [[ -f "$1" ]]; then
      print -r -- "$(wc -l < "$1" | tr -d ' ')"
    else
      print -r -- 0
    fi
  }

  # --- the profile -----------------------------------------------------

  Describe 'the profile'
    It 'logs in as the MySQL user named after the IAM user'
      run_query staging
      When call profile_has "user = 'dummy.user'"
      The output should equal 1
    End

    It 'uses the token as the password'
      run_query staging
      When call profile_has "password = 'dummy-token?X-Amz-Signature=abc&X-Amz-Expires=900'"
      The output should equal 1
    End

    It 'enables TLS with the RDS CA bundle and the cleartext plugin'
      run_query staging
      When call grep -cE "^(ssl_ca = '${HQ_SQL_CACHE_DIR}/rds-eu-central-1-bundle.pem'|enable_cleartext_plugin = true)$" "$STUB_STATE/last_config"
      The output should equal 2
    End

    It 'connects to the address that MagicDNS resolved'
      run_query staging
      When call profile_has "host = '10.20.30.40'"
      The output should equal 1
    End

    It 'signs the token for the RDS hostname, not the resolved address'
      run_query staging
      When call grep -c -- "--hostname api-staging-db.dummy.eu-central-1.rds.amazonaws.com --port 3306 --username dummy.user" "$STUB_STATE/aws_calls"
      The output should equal 1
    End

    It 'uses the production instance for prod'
      run_query prod
      When call grep -c "describe-db-instances --db-instance-identifier api-production-db" "$STUB_STATE/aws_calls"
      The output should equal 1
    End

    It 'keeps the harlequin config default profile'
      run_query staging
      When call profile_has 'default_profile = "none"'
      The output should equal 1
    End

    It 'is deleted after the run'
      run_query staging
      When call test -e "$(cat "$STUB_STATE/last_config_path")"
      The status should be failure
    End
  End

  Describe 'the RDS CA bundle'
    It 'is downloaded once'
      run_query staging
      run_query prod
      When call count_lines "$STUB_STATE/curl_calls"
      The output should equal 1
    End
  End

  # --- failures --------------------------------------------------------

  Describe 'usage'
    It 'rejects an unknown environment with exit 2'
      When call hq nonsense
      The status should equal 2
      The stderr should include "usage:"
    End
  End

  Describe 'an expired AWS session'
    It 'tells the user to run aws login'
      export STUB_AWS_MODE=expired
      When call hq staging -c "SELECT 1"
      The status should equal 1
      The stderr should include "Run \`aws login\`"
    End

    It 'never starts the runner'
      export STUB_AWS_MODE=expired
      run_query staging || true
      When call count_lines "$STUB_STATE/hsql_args"
      The output should equal 0
    End
  End

  Describe 'an assumed role'
    It 'is refused, because the MySQL users are named after IAM users'
      export STUB_AWS_MODE=role
      When call hq staging -c "SELECT 1"
      The status should equal 1
      The stderr should include "is not an IAM user"
    End
  End

  Describe 'an unreachable host'
    It 'names Tailscale in the error'
      export STUB_NC_EXIT=1
      When call hq staging -c "SELECT 1"
      The status should be failure
      The stderr should include "Tailscale"
    End
  End

  Describe 'an access-denied error'
    It 'says that the MySQL user can be missing'
      export STUB_HSQL_MODE=denied
      When call hq prod -c "SELECT 1"
      The status should equal 1
      The stderr should include "MySQL refused dummy.user on api-production-db"
    End
  End

  Describe 'a SQL error'
    It 'fails without the access-denied explanation'
      export STUB_HSQL_MODE=sqlerror
      When call hq staging -c "SELECT 1"
      The status should equal 1
      The stderr should include "1064"
      The stderr should not include "MySQL refused"
    End
  End

  # --- runners and output ----------------------------------------------

  Describe 'the TUI'
    It 'runs harlequin with the production theme'
      run_query --tui prod
      When call profile_has 'theme = "monokai"'
      The output should equal 1
    End
  End

  Describe 'output'
    It 'carries only the rows on stdout'
      When call hq staging -c "SELECT 1"
      The output should equal "query-ok"
    End

    It 'reports the login on stderr under HQ_SQL_DEBUG'
      export HQ_SQL_DEBUG=true
      When call hq staging -c "SELECT 1"
      The output should equal "query-ok"
      The stderr should include "logging in to api-staging-db as dummy.user"
    End
  End
End
