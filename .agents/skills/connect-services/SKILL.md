---
name: connect-services
description: "Verifies configured service access using an external credentials file. Use when asked to connect the contour, check credentials or load service-specific environment variables."
---

# connect-services

Follow [AGENTS.md](../../../AGENTS.md) throughout.

1. Read [knowledge/access/contour.md](../../../knowledge/access/contour.md) — the service → credential map, and keep [docs/plans/01-contour-access.md](../../../docs/plans/01-contour-access.md) updated.
2. Run `sh tools/init-access-config.sh`; it copies [docs/access/credentials.example.yaml](../../../docs/access/credentials.example.yaml) to the external credential file and refuses to overwrite it. The user fills that file privately.
3. Never request the SSO password. Use the service-specific credential in the map; for Selenoid this is `handle:selenoidToken`.
4. Run `sh tools/check-access.sh` and report what was actually verified. Optional machine access can be SKIP; public hub status does not verify a farm token.
5. Use `--export` only through `eval "$(sh tools/check-access.sh --export)"` in a trusted shell with tracing off; the raw output contains secrets.
6. Never print, commit or paste secret values or raw response bodies.

## Completion
Report per-service status with safe evidence, never the credential.
A missing credential is BLOCKED with the issuing location, not a guessed value.

Example request: Connect this project to the contour and verify access to every service.
