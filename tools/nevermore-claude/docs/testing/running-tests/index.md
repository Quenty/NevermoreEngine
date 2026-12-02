---
title: Running Tests
sidebar_position: 2
---
<!-- Copied from docs/testing/running-tests/index.md by tools/nevermore-claude/scripts/sync-docs.mjs. Edit the source, not this copy. -->

# Running tests

## Single package

From a package directory with a `deploy.nevermore.json`:

```bash
# Run locally via studio-bridge (default)
nevermore test

# Run via Roblox Open Cloud
nevermore test --cloud

# Show execution logs
nevermore test --logs
```

Options:
| Flag | Description |
|------|-------------|
| `--cloud` | Run tests via Open Cloud instead of locally |
| `--logs` | Show execution logs. On by default with `--script-text` and `--script-file`; pass `--no-logs` to suppress |
| `--api-key` | Roblox Open Cloud API key (`--cloud` only) |
| `--universe-id` | Override universe ID from deploy.nevermore.json |
| `--place-id` | Override place ID from deploy.nevermore.json |
| `--script-template` | Override script template path |
| `--script-text` | Luau code to execute directly instead of the configured template. Implies `--logs` |
| `--script-file` | Like `--script-text`, read from a file, for scripts too long for the command line. Open Cloud refuses scripts over 4 MB |

## Batch testing

Run tests across multiple packages, with automatic change detection:

```bash
# Test packages changed vs origin/main
nevermore batch test

# Test uncommitted changes in the working tree, plus their dependents
nevermore batch test --cloud --base HEAD

# Test all packages with test targets
nevermore batch test --all

# Run via Open Cloud with concurrency
nevermore batch test --cloud --concurrency 3

# Write JSON results to file
nevermore batch test --output results.json

# Build the test places without an API key, then run them elsewhere
nevermore batch bundle my-change.nevermore.tests.tar --test
nevermore batch test --cloud --bundle my-change.nevermore.tests.tar
```

Options:
| Flag | Description |
|------|-------------|
| `--cloud` | Run tests via Open Cloud instead of locally |
| `--all` | Test all packages, not just changed ones |
| `--base` | Git ref to diff against (default: `origin/main`) |
| `--concurrency` | Max parallel tests (default: 1 local, 3 cloud) |
| `--output` | Write JSON results to a file |
| `--limit` | Max number of packages to test |
| `--logs` | Show execution logs for all packages |
| `--bundle <file>` | Run the places in a `*.nevermore.tests.tar` written by `nevermore batch bundle --test` instead of finding and building packages. Works locally or with `--cloud`. Uploads to `--batch-place-id`/`--batch-universe-id`, or else to the test place this checkout gives one of the bundled packages, never to one the bundle names |

`nevermore batch bundle <file> --test` builds the same combined places `batch test` would, writes them with a manifest into one uncompressed tar (`tar -tf` lists it), and stops. It takes `--base`, `--all`, `--limit` and `--max-place-mb`, and needs no API key.

## Credential resolution

The CLI resolves API credentials in this order (first match wins):

1. `--api-key` CLI flag
2. `ROBLOX_OPEN_CLOUD_API_KEY` environment variable
3. `ROBLOX_UNIT_TEST_API_KEY` environment variable (backwards compat)
4. `~/.nevermore/credentials.json` (stored via `nevermore login`)

In interactive mode, if no credentials are found, the CLI prompts inline. In `--yes` (CI) mode, it errors immediately.

## Linux headless testing

Studio can run headlessly on Linux via Wine, enabling E2E tests in devcontainers and GitHub Actions without a display or GPU. The `studio-bridge` CLI handles all environment setup:

```bash
# One-time setup
studio-bridge linux setup --install-deps
studio-bridge linux inject-credentials  # reads $ROBLOSECURITY env var

# Run tests the same as on Windows/macOS
nevermore test
```

Prerequisites (Wine 11, Xvfb, openbox, Mesa llvmpipe) are documented in `tools/studio-bridge/src/linux/README.md`. The `linux setup --install-deps` flag installs everything on Debian/Ubuntu but is opt-in — it never runs sudo automatically.

For CI, set `ROBLOSECURITY` as a repository or Codespace secret. The `.github/workflows/studio-linux-e2e.yml` workflow demonstrates the full flow.
