# hq-sql logs in with an IAM token, not a 1Password password

Supersedes [0003](0003-hq-sql-credential-cache.md).

The Fractory API databases moved to IAM database authentication. An admin
switched the production MySQL user to `AWSAuthenticationPlugin`, so the
password in the 1Password item stopped working on production (error 1045). The
staging user can be switched at any time in the same way.

`hq-sql` now logs in as the MySQL user that is named after the IAM user. The
password is a token from `aws rds generate-db-auth-token`.

## How a run logs in

1. `aws sts get-caller-identity` gives the IAM user name. An assumed role is
   refused, because no MySQL user is named after a role.
2. `aws rds describe-db-instances` gives the endpoint and the port of
   `api-staging-db` or `api-production-db`.
3. `aws rds generate-db-auth-token` signs a 15-minute token for that endpoint.
   The signing is local: there is no network call and no prompt.
4. The ephemeral profile gets the token as the password, the RDS CA bundle as
   `ssl_ca`, and `enable_cleartext_plugin = true`. MySQL needs the cleartext
   plugin to receive the token, and RDS refuses it without TLS.
5. The host is the address that Tailscale MagicDNS resolved, as before. The
   token stays signed for the RDS hostname, because RDS checks the signature
   against its own endpoint. Both were tested on staging and production on
   2026-12-08.

## Consequences

- No secret reaches disk. The credential cache, its two clocks, its lock, and
  `--refresh` and `--forget` are deleted. Only the public RDS CA bundle is
  cached, in `$XDG_CACHE_HOME/hq-sql`.
- The `aws login` session replaces Touch ID. While the session lasts, there is
  no prompt. When it expires, `hq-sql` says "Run `aws login`" and exits 1.
- Each run makes 2 AWS API calls, about 1 second. A cache of the IAM user name
  and the endpoint can remove that cost. It is not built, because a cache keyed
  wrongly (by `AWS_PROFILE`) logs in as the wrong user.
- The MySQL grants decide what a login may do. On production the user is
  read-only. On staging the user can write. The owner accepted this on
  2026-12-08. The `fractory-db` agent skill tells agents to run read queries only.
- IAM allows every member of the `developers` group to log in to both
  instances. A login still fails when no admin created the MySQL user. On an
  access-denied error, `hq-sql` says so.
- The TUI checks the token only at login. A harlequin reconnect after 15
  minutes fails. Restart `hq-staging` or `hq-prod`.
- `OP_SERVICE_ACCOUNT_TOKEN` no longer applies. A headless machine needs AWS
  credentials of an IAM user that has a MySQL user.
