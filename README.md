# Ansible role: identity

[![CI](https://github.com/zapotocnylubos/ansible-role-identity/actions/workflows/ci.yml/badge.svg)](https://github.com/zapotocnylubos/ansible-role-identity/actions/workflows/ci.yml)

One sign-in for every app. People sign in with their Google Workspace account, and only accounts of the domains you
list get in. Each app is an OpenID Connect client of one issuer and never sees a password.

The issuer is [Dex](https://dexidp.io) as a Compose stack, deployed by
[`zapotocnylubos.compose_app`](https://github.com/zapotocnylubos/ansible-role-compose-app). It is configured entirely
from inventory: the Google client, the domains and the apps.

## What you get

- **Signing in to an app:** a person opens the app, which sends them to `https://id.example.com/auth`. Dex sends them
  straight on to Google, since Google is the only way in, and Google back to the app, signed in. Google asks for
  consent the first time only.
- **Company accounts only:** Google is asked for an account of your domains (`hd=`), and Dex checks the domain of the
  account it gets, at sign-in and at every refresh. With the Google client made as "Internal", Google refuses other
  accounts itself, with its own "Access blocked" page; the person then uses their company account.
- **For each app:** a client id, a secret derived from `identity_secret` (see [Connecting an app](#connecting-an-app)),
  and the exact addresses it may send people back to. A sign-in for an app Dex does not know, or back to an address
  the app does not have, ends on Dex's error page, sending nobody anywhere.
- **The issuer's pages for apps:** `/.well-known/openid-configuration`, `/keys`, `/token` and `/userinfo` at
  `identity_url`. Only the code flow and refresh are offered.
- **Sessions:** an app's tokens last 1 hour; it then refreshes them through Dex, which asks Google again. A person
  suspended or deleted in Workspace is out within the hour of every app that ends its session with the token or
  refreshes it; an app that keeps a session of its own longer says so in its README. A refresh token lasts while it
  is used at least weekly, and 30 days at most.
- **Restarts sign nobody out:** Dex keeps its signing keys and sessions in its store.
- **Locked down:** Dex runs as the image's own `dex` user (uid 1001), read-only, with every capability dropped. Its
  configuration, which holds the secrets, reaches it only as a Compose secret. Its health and metrics stay inside the
  container.
- A pinned version, updated by Renovate. Safe to run again; check mode changes nothing.

There is no page of Dex's own for people: no account page, no list of apps, no sign-out. People manage their account
at Google; see [Good to know](#good-to-know).

## Requirements

- Docker Engine 28 or later with the Compose plugin 2.33 or later, for example from
  [`zapotocnylubos.docker`](https://github.com/zapotocnylubos/ansible-role-docker).
- A public front that ends TLS for `identity_url` and passes it to Dex, such as Pangolin (see [Recipes](#recipes)):
  people's browsers and every app reach the issuer at that address.
- The host reaches Google: Dex fetches Google's discovery at start, and does not start without it.
- A Google OAuth client, made once by hand (see [Recipes](#recipes)).

## Install

```yaml
# requirements.yml
roles:
  - name: zapotocnylubos.identity
    src: git+https://github.com/zapotocnylubos/ansible-role-identity.git
    version: v1.0.1
  - name: zapotocnylubos.compose_app
    src: git+https://github.com/zapotocnylubos/ansible-role-compose-app.git
    version: v1.0.2
collections:
  - name: community.docker
    version: 5.4.2
```

## Quick start

```yaml
# group_vars/all.yml: the consuming apps' hosts derive their secrets from it too
identity_url: https://id.example.com
identity_secret: "{{ vault_identity_secret }}"
identity_clients:
  - id: grafana
    name: Grafana
    redirect_uris:
      - https://grafana.example.com/login/generic_oauth
identity_google:
  client_id: 1234-abc.apps.googleusercontent.com
  client_secret: "{{ vault_identity_google_client_secret }}"
  domains:
    - example.com
```

```yaml
# playbook.yml
- name: Identity
  hosts: identity
  become: true
  roles:
    - zapotocnylubos.identity
```

Then put the front in place, give each app its values, and sign in to the app.

## Options

| Variable               | Default  | What it does                                                                           |
| ---------------------- | -------- | -------------------------------------------------------------------------------------- |
| `identity_url`         | required | The issuer, `https://<host>` with no path. Permanent: recorded on the first run, a change refused. |
| `identity_secret`      | required | At least 32 characters, in Vault. Every app's secret is derived from it.                |
| `identity_clients`     | required | The apps, at least one: `id` (lowercase letters, digits and `-`, unique), `name`, `redirect_uris` (exact `https` addresses) and `version` (default `1`). |
| `identity_google`      | required | The Google OAuth client: `client_id`, `client_secret` (in Vault), and `domains`, the Workspace domains whose accounts may sign in, at least one. |
| `identity_port`        | `5556`   | The port on the host's loopback where Dex answers; empty publishes nothing.              |
| `identity_dex_version` | pinned   | Dex's exact version.                                                                    |

The stack is `identity` in `/srv/identity`, its service `dex`, its network `identity`. A front on that network reaches
Dex as `identity-dex-1:5556`. The issuer the host was set up with is in `/var/lib/identity/issuer`, and the marker that
the stack is the role's in `/var/lib/identity/stack`: a container, network or directory of the stack's name without
it is refused, never adopted.

## Connecting an app

An app is given the issuer's address, its client id and its secret. Most apps read the rest from the discovery
document; for one that needs each address:

| What                  | Value                                  |
| --------------------- | -------------------------------------- |
| Issuer                | `https://id.example.com`               |
| Authorization URL     | `https://id.example.com/auth`          |
| Token URL             | `https://id.example.com/token`         |
| Keys (JWKS) URL       | `https://id.example.com/keys`          |
| User info URL         | `https://id.example.com/userinfo`      |
| Scopes                | `openid profile email`, and `offline_access` to stay signed in past the hour |

The secret is derived, so it is written only once, in Vault, as `identity_secret`. In the app's inventory:

```yaml
client_secret: "{{ ('client:grafana:1:' ~ identity_secret) | hash('sha256') }}"
```

with the client's `id` and `version`. The person's id is the token's `sub`; their address is `email`, verified by
Google, and in one of your domains. Groups are not passed. **Dex cannot keep a person out of one app,** so each app
decides who may in, by email, and keys people by `sub`.

**Rotate one app's secret** by raising its `version`, then applying this role and the app's; sign-ins to that app fail
between the two. Any change to `identity_clients` recreates Dex, so sign-ins to every app fail for the few seconds it
starts; nobody is signed out. **Rotate them all** by changing `identity_secret`, then applying this role and every app's.

## Good to know

- **Sign-out** signs a person out of the app only. Google keeps its session, so signing in again takes one click and
  no password. To sign out fully, sign out of Google too.
- **One device per app at a time stays refreshed.** Dex keeps one refresh token per person per app, so signing in to
  an app on a second device ends the first device's at its next refresh, within the hour. A page load there signs the
  person straight back in through Google; what an open page does in the background, such as a dashboard's refresh,
  fails until it is reloaded.
- **Removing a person** is suspending or deleting them in Workspace: they cannot sign in again, and are out within the
  hour of every app that ends its session with the token. Taking them off an app's own list is that app's business; see its README for when it takes
  effect.
- **While identity is down,** nobody can sign in; people already signed in stay for up to an hour. Each app keeps a
  way in of its own, such as a local admin, and its README says how.
- **Dex does not start** while Google's discovery is out of reach, and restarts until it is back.
- **The issuer never changes.** Every app knows people by it, so a new one makes everyone a new user in every app. To
  do that on purpose, remove `/var/lib/identity/issuer` and apply with the new `identity_url`; change the Google
  client's redirect URI and every app's settings with it.
- **Dex's store** in `/srv/identity/dex` holds its signing keys and sessions, nothing else, and is not backed up.
  Losing it signs everyone out. Google then sends Dex no new refresh token to a person who already consented, so
  their sessions last an hour at a time until they remove the app once at
  [Google's third-party access page](https://myaccount.google.com/connections) and sign in again.
- **An app on the same host as Dex** reaches the issuer at its public address, through the front. The host must
  reach its own public address (hairpin), or the app's sign-ins fail at the token exchange.
- **Clocks:** tokens carry their times. A host whose clock is off by minutes refuses tokens; keep NTP running.

### When sign-in fails

1. `https://id.example.com/.well-known/openid-configuration` answers from outside: else the front, its TLS or DNS.
2. `docker compose --project-name identity logs dex` on the host: Google unreachable, or a configuration Dex refused.
3. Google's page says the redirect URI does not match: the Google client's authorized redirect URI must be
   `https://id.example.com/callback`, exactly.
4. Dex's page says the client or redirect is unknown: the app's id or redirect address differs from `identity_clients`.
5. The app reports `invalid_client` at the token exchange: its secret differs, often an app not yet applied after a
   change of `version` or `identity_secret`.
6. The app reports a token not yet valid or expired: a clock.

## Recipes

**The Google client.** In the [Google Cloud console](https://console.cloud.google.com), in a project of your
organization:
1. Google Auth Platform → Branding: the app's name, and your domain under authorized domains.
2. Audience: user type **Internal**, so that only your organization's accounts can sign in.
3. Clients → Create client: type Web application, authorized redirect URI `https://id.example.com/callback`.
4. Put the client id in `identity_google.client_id` and the secret in Vault.

**The front, with [`zapotocnylubos.pangolin`](https://github.com/zapotocnylubos/ansible-role-pangolin):** a public
resource on the identity host's site, without Pangolin's own sign-in in front of it:

```yaml
pangolin_site_networks:
  - name: identity
pangolin_site_resources:
  identity:
    name: Identity
    protocol: http
    full-domain: id.example.com
    auth:
      sso-enabled: false             # Dex is the sign-in itself
    targets:
      - hostname: identity-dex-1
        port: 5556
        method: http
```

Set `identity_port: ""` when nothing on the host needs Dex on its loopback.

**Watch it** with [`zapotocnylubos.monitoring`](https://github.com/zapotocnylubos/ansible-role-monitoring): the
issuer from outside, through the front, and its certificate with it.

```yaml
monitoring_uptime_checks:
  - name: identity
    url: https://id.example.com/.well-known/openid-configuration
    conditions:
      - "[STATUS] == 200"
      - "[BODY].issuer == https://id.example.com"
```

## Upgrading and rolling back

- **A new Dex version,** from Renovate or a new release of the role, recreates Dex: sign-ins fail for the few seconds
  it starts, and nobody is signed out.
- **Dex 2.46.0 and 2.46.1** hang on their store at the first token refresh, an hour after people sign in, and every
  sign-in with them; Renovate skips them, and the tests refresh a token on the pinned Dex. Going from 2.46.1 back to
  the pinned Dex keeps the store and signs nobody out.
- **Going back** is pinning the previous version and applying it. A Dex release may migrate its store; if the older
  Dex refuses it, remove `/srv/identity/dex` and apply: everyone signs in again (see Good to know about Google's
  refresh tokens).

## Development

```sh
bin/setup                   # the pinned tools in .venv, the collections, and the roles it uses
.venv/bin/yamllint .
.venv/bin/ansible-lint
.venv/bin/molecule test     # a host with Docker inside: needs Docker, and the internet for Google's discovery
```

Molecule runs a Debian 13 host with Docker inside and the identity stack, with a Google client of made-up values:
Google's discovery is real, so a sign-in goes as far as Google's door. The tests cover:
- the discovery document, with the issuer, its addresses (user info included), and only the code flow and refresh;
- a sign-in as an app starts it, followed to Google, asked for an account of the listed domain, back to the issuer's
  callback, with offline access and without forced consent;
- an unknown app and an address an app does not have, refused on Dex's page without a redirect;
- each app's derived secret taken and a wrong one refused, with the version part of it;
- rotating one app's secret by its version: the old secret refused, the new one taken, the other app's kept;
- Dex's port on the loopback only, its user, and its store's owner;
- a restart keeping the signing key;
- a token refreshed as an app does every hour, and Dex answering after it, on a Dex with a password from the pinned
  image and a store of the same kind;
- the way back from Dex 2.46.1, the store kept with its signing key;
- the issuer recorded, and refusals: a new issuer, an issuer with a path or without https, a short secret, no apps,
  an app without an id, an id twice, a name that is not text, a redirect without https or given as one string, a
  version of 0, a Google client without its id, no domains, domains as one string, a domain with an @ or twice, a bad
  port, and a stack the role did not make; nothing changed by any of them;
- a new issuer on purpose, its record removed as the refusal says, served and recorded; and the first one back;
- no port published when `identity_port` is empty;
- Dex healthy past three health checks, never restarted or killed for its memory;
- check mode on a fresh host and on a converged one, and idempotence.

## License

MIT
