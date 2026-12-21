# Changelog

## 1.0.0 (2026-12-21)

- Dex as a Compose stack, deployed by the compose_app role: the OpenID Connect issuer apps sign people in with, and
  people sign in to it with their Google Workspace account, of the listed domains only.
- The apps as static clients, each with a secret derived from one secret, rotated alone by its version.
- Only the code flow and refresh; 1-hour tokens, refreshed against Google; the issuer recorded and a change refused,
  and a stack of its name the role did not make refused.
