# Changelog

## 1.0.1 (2026-12-21)

- Dex 2.45.1 instead of 2.46.1, which hangs on its SQLite store at the first token refresh: an hour after people
  signed in, every sign-in through it froze until Dex was restarted, and froze again at the next refresh. The upgrade
  recreates Dex on the store it has; nobody is signed out.
- Renovate skips Dex 2.46.0 and 2.46.1, and the tests refresh a token on the pinned Dex's image and kind of store.

## 1.0.0 (2026-12-21)

- Dex as a Compose stack, deployed by the compose_app role: the OpenID Connect issuer apps sign people in with, and
  people sign in to it with their Google Workspace account, of the listed domains only.
- The apps as static clients, each with a secret derived from one secret, rotated alone by its version.
- Only the code flow and refresh; 1-hour tokens, refreshed against Google; the issuer recorded and a change refused,
  and a stack of its name the role did not make refused.
