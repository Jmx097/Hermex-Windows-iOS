# Hermex-Windows-iOS

A portable rebuild kit for exposing a Hermex-compatible mobile endpoint from an existing Hermes host without breaking the primary Hermes dashboard or public route.

This repo packages the proven additive pattern we validated live:
- dedicated loopback `hermes-webui` runtime on `127.0.0.1:8788`
- separate Hermex-only password and state dir
- dedicated systemd unit
- additive nginx listener on a separate TLS port such as `:4443`
- verification via `/health`, `/api/auth/status`, `POST /api/auth/login`, then cookie-backed `logged_in: true`

## What this is for

Use this when:
- Hermex iOS needs a clean server URL and password-auth flow
- your main Hermes surface already does other things and should stay untouched
- you want a rebuildable, low-risk mobile lane that can be recreated on a fresh Hermes instance

This is **not** the phone app itself and **not** a Windows desktop binary. It is an operator kit for standing up the backend shape Hermex expects.

## Repo contents

- `skill/SKILL.md`
  - reusable Hermes skill describing the full decision flow, rebuild pattern, pitfalls, and verification checklist
- `templates/hermes-webui-hermex.env.example`
  - env template for the dedicated Hermex-only web UI runtime
- `templates/hermes-webui-hermex.service`
  - systemd unit template for the dedicated Hermex service
- `templates/hermex-4443.nginx.conf.example`
  - additive nginx example for exposing the mobile endpoint on a separate TLS port
- `scripts/verify-hermex-endpoint.sh`
  - end-to-end verification helper for health, auth status, login, and post-login session state

## Quick start

1. Place a dedicated `hermes-webui` checkout on the server, for example:
   - `/opt/hermes-webui-hermex`
2. Copy `templates/hermes-webui-hermex.env.example` to:
   - `/root/.config/hermes-webui-hermex.env`
3. Set a new strong value for `HERMES_WEBUI_PASSWORD`.
4. Install the systemd unit from `templates/hermes-webui-hermex.service` to:
   - `/etc/systemd/system/hermes-webui-hermex.service`
5. Install the nginx template from `templates/hermex-4443.nginx.conf.example` to something like:
   - `/etc/nginx/conf.d/<host>.hermex-4443.conf`
6. Reload services:

```bash
systemctl daemon-reload
systemctl enable --now hermes-webui-hermex.service
nginx -t
systemctl reload nginx
```

7. Verify:

```bash
./scripts/verify-hermex-endpoint.sh https://example.com:4443 '<password>'
```

## What to hand to the Hermex client

- Server URL:
  - `https://example.com:4443`
- Password:
  - the value of `HERMES_WEBUI_PASSWORD`
- Custom headers:
  - none

## Important behavior

- Hermex is a **client** connecting to an existing backend.
- It does **not** launch a server on the phone.
- Prefer a separate origin or port instead of trying to wedge mobile access into an existing dashboard path.

## Notes for fresh rebuilds

The packaged skill is designed to be easy to replay on a clean Hermes host. If you are using Hermes locally, you can load the included skill content into your own skill library and reuse the templates as-is.
