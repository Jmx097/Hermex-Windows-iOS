---
name: hermex-mobile-endpoint-export
description: Use when packaging a safe additive Hermex mobile endpoint on an existing host without breaking the current Hermes dashboard or mixed-purpose public routes.
version: 1.0.0
author: Hermes Agent
license: MIT
metadata:
  hermes:
    tags: [hermes, hermex, mobile, endpoint, nginx, systemd, reverse-proxy, safe-additive]
    related_skills: [hermes-agent, hermes-remote-access, mobile-client-endpoint-onboarding]
---

# Hermex Mobile Endpoint Export

## Overview

Use this skill when a user wants a Hermex-compatible mobile endpoint but already has a live Hermes dashboard, API, or mixed-purpose hostname that should not be disturbed.

The safe additive pattern is to leave the existing public route alone and stand up a separate `hermes-webui` instance on its own loopback port, state directory, and password, then expose it on a separate origin for Hermex only.

## When to Use

- The current public hostname passes `/health` but fails Hermex onboarding auth.
- The current host is a dashboard/API split surface rather than a clean `hermes-webui` backend.
- The user explicitly wants low-risk additive changes.
- Hermex is asking for a Tailscale URL or server URL and the operator needs to know whether the app launches a new backend or connects to an existing one.

Do **not** use this skill when:
- the user wants to replace their existing public host in place,
- the endpoint is already a clean `hermes-webui` origin,
- or the operator only needs a one-off curl check without packaging the workflow.

## Core Decision Rules

1. **Hermex is a client, not a server launcher.**
   - The app connects to an existing backend.
   - It does not spin up a fresh app runtime on the server.

2. **Classify the public surface before changing anything.**
   - Probe `/health`.
   - Probe `/api/auth/status`.
   - If `/api/auth/status` returns cookie/login mismatch signals, redirects, or dashboard-specific auth behavior, treat the host as non-Hermex-compatible.

3. **Prefer a separate origin over path tricks.**
   - Hermex normalizes to the origin and strips path/query/fragment.
   - Do not rely on `/mobile` or `/desktop` onboarding URLs for this client class.
   - Use a dedicated hostname when available.
   - Safe fallback: same hostname on a separate TLS port such as `:4443`.

## Safe Additive Pattern

### 1. Create a separate WebUI runtime

Use a dedicated environment file with at least:

```env
HERMES_WEBUI_HOST=127.0.0.1
HERMES_WEBUI_PORT=8788
HERMES_WEBUI_STATE_DIR=/root/.hermes/webui-hermex
HERMES_WEBUI_PASSWORD=<strong-random-password>
```

Important:
- keep it bound to loopback,
- use a separate state directory,
- and use a dedicated password.

### 2. Run it under its own service

Example systemd unit:

```ini
[Unit]
Description=Hermes WebUI for Hermex mobile endpoint
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=/opt/hermes-webui-hermex
EnvironmentFile=/root/.config/hermes-webui-hermex.env
ExecStart=/bin/bash /opt/hermes-webui-hermex/start.sh --foreground
Restart=on-failure
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
```

Then:

```bash
systemctl daemon-reload
systemctl enable --now hermes-webui-hermex.service
systemctl status hermes-webui-hermex.service --no-pager
```

### 3. Expose it on a distinct public origin

Safe fallback nginx pattern for same host, separate TLS port:

```nginx
server {
    listen 4443 ssl;
    listen [::]:4443 ssl;
    server_name example.com;

    ssl_certificate /etc/letsencrypt/live/example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/example.com/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;

    location / {
        proxy_pass http://127.0.0.1:8788;
        proxy_http_version 1.1;
        proxy_set_header Host 127.0.0.1:8788;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_read_timeout 86400;
    }
}
```

Validate and reload:

```bash
nginx -t
systemctl reload nginx
```

## Fresh Hermes Instance Rebuild

Use this exact rebuild flow on a clean host when you want the same additive Hermex setup without disturbing the main Hermes surface.

### Inputs you need
- A working Hermes installation already serving the main site you do **not** want to break.
- A clone or copy of `hermes-webui` placed at a dedicated path such as:
  - `/opt/hermes-webui-hermex`
- A public hostname already terminating TLS, or permission to expose a separate TLS port.
- A new strong password for the Hermex-only endpoint.

### Files to create from templates
This skill includes reusable templates:
- `templates/hermes-webui-hermex.env.example`
- `templates/hermes-webui-hermex.service`
- `templates/jon.plinkosolutions.com.hermex-4443.conf.example`

Recommended live paths:
- `/root/.config/hermes-webui-hermex.env`
- `/etc/systemd/system/hermes-webui-hermex.service`
- `/etc/nginx/conf.d/<host>.hermex-4443.conf`

### Rebuild steps
1. Create the env file with a unique password and dedicated state dir.
2. Install the dedicated systemd unit.
3. Install the additive nginx listener on a separate origin or TLS port.
4. Run:
   ```bash
   systemctl daemon-reload
   systemctl enable --now hermes-webui-hermex.service
   nginx -t
   systemctl reload nginx
   ```
5. Verify loopback and public auth behavior before handing it to the user.

### Password rotation workflow
If you need to rotate the mobile endpoint password later:
1. Replace `HERMES_WEBUI_PASSWORD` in `/root/.config/hermes-webui-hermex.env`
2. Restart the service:
   ```bash
   systemctl restart hermes-webui-hermex.service
   ```
3. Re-verify `/health`, `/api/auth/status`, login, and post-login `logged_in: true`.

## Validation Workflow

Run these checks on both loopback and the public Hermex origin:

```bash
curl -sS -i http://127.0.0.1:8788/health
curl -sS -i http://127.0.0.1:8788/api/auth/status
curl -sS -i https://example.com:4443/health
curl -sS -i https://example.com:4443/api/auth/status
```

Expected healthy signals:
- `/health` returns 200.
- `/api/auth/status` returns 200 JSON.
- `auth_enabled: true`
- `password_auth_enabled: true`
- `logged_in: false` before login.

Then verify login:

```bash
curl -sS -i -c /tmp/hermex-cookie.txt \
  -X POST https://example.com:4443/api/auth/login \
  -H 'Content-Type: application/json' \
  --data '{"password":"<password>"}'

curl -sS -b /tmp/hermex-cookie.txt https://example.com:4443/api/auth/status
```

Expected result:
- login returns `200` with `{"ok": true}`
- subsequent auth status returns `logged_in: true`

## Current Proven Pattern

The workflow has now been proven live on this shape:
- dedicated loopback WebUI on `127.0.0.1:8788`
- dedicated env file at `/root/.config/hermes-webui-hermex.env`
- dedicated systemd unit `hermes-webui-hermex.service`
- additive public endpoint on `https://<host>:4443`
- verification via `/health`, `/api/auth/status`, `POST /api/auth/login`, then cookie-backed `logged_in: true`

Treat these as the default rebuild pattern unless the new host has a cleaner dedicated hostname available.

## What to Hand the User

Always return these exact fields:

1. **Server URL**
   - origin only, for example:
   - `https://example.com:4443`

2. **Password**
   - the dedicated `HERMES_WEBUI_PASSWORD` for the mobile endpoint

3. **Custom headers**
   - none by default

4. **Interpretation**
   - this is the existing app connecting to an existing backend,
   - not launching a fresh server.

## Common Pitfalls

1. Reusing the live dashboard host on port 443 and breaking existing routes.
2. Treating a healthy `/health` on a split host as proof of Hermex readiness.
3. Using a subpath instead of a distinct origin.
4. Forgetting a separate state directory.
5. Forgetting to test authenticated status after login.
6. Exposing loopback WebUI directly without TLS or an explicit trust boundary.

## Verification Checklist

- [ ] Existing live host remains unchanged on its original route.
- [ ] Separate `hermes-webui` instance is running on its own loopback port.
- [ ] Separate password and state directory are in use.
- [ ] Public Hermex origin returns 200 for `/health`.
- [ ] Public Hermex origin returns 200 JSON for `/api/auth/status`.
- [ ] Login succeeds with `POST /api/auth/login`.
- [ ] Auth status flips to `logged_in: true` after cookie-auth login.
- [ ] Final user instructions include origin only, password required, and no custom headers unless explicitly needed.
