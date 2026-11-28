# OpenCode v2 for GigaChat Ultra

[![Release](https://img.shields.io/github/v/release/Widlar/opencode-gigachat-plugin?sort=semver)](https://github.com/Widlar/opencode-gigachat-plugin/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![TypeScript](https://img.shields.io/badge/TypeScript-5.x-3178c6?logo=typescript&logoColor=white)](https://www.typescriptlang.org/)
[![OpenCode 2.x](https://img.shields.io/badge/OpenCode-2.x-111111)](https://opencode.ai)
[![GigaChat 3 Ultra](https://img.shields.io/badge/GigaChat-3%20Ultra-00A650)](https://developers.sber.ru/docs/ru/gigachat/overview)

A native **OpenCode 2.x** plugin for **Sber GigaChat**, built around
**GigaChat-3-Ultra** as the flagship model. It exposes GigaChat through a local
OpenAI-compatible endpoint, so tools, streaming, images, audio and multi-turn
agent sessions work without patching `globalThis.fetch`.

> **1.0.3 fix:** OpenCode 2.x sends `max_completion_tokens`, not `max_tokens`.
> Earlier builds ignored it and silently capped every completion at **1024
> output tokens**. Long answers and, more importantly, long tool-call arguments
> were cut in half — most visible on the verbose Ultra model. This release maps
> the field correctly.

---

## Table of contents

- [Why this fork](#why-this-fork)
- [Features](#features)
- [Requirements](#requirements)
- [Quick install (one command)](#quick-install-one-command)
- [Manual installation](#manual-installation)
- [Authentication](#authentication)
- [Models](#models)
- [Usage](#usage)
- [Reasoning](#reasoning)
- [Images and audio](#images-and-audio)
- [Multiple accounts](#multiple-accounts)
- [Configuration reference](#configuration-reference)
- [TLS and corporate proxies](#tls-and-corporate-proxies)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [Releases](#releases)
- [Acknowledgements](#acknowledgements)
- [License](#license)

## Why this fork

OpenCode 2 does not route provider traffic through `globalThis.fetch`, so the
original V1 interceptor cannot work there. This repository ships a V2 build:
the plugin starts a local HTTP endpoint and registers a `gigachat` provider that
points at it. The plugin keeps ownership of OAuth, TLS and both format
translations.

The main fix in this fork is output-token handling. OpenCode 2's
OpenAI-compatible provider sends:

```json
{ "max_completion_tokens": 8192 }
```

The upstream translator read only `max_tokens` and fell back to `1024`:

```ts
// before
max_tokens: openAiBody.max_tokens ?? 1024
```

With GigaChat-3-Ultra this truncated long replies and produced invalid or
incomplete tool calls. The fix accepts, in order:

```ts
max_tokens:
  openAiBody.max_completion_tokens ??
  openAiBody.max_tokens ??
  openAiBody.max_output_tokens ??
  1024
```

Verified against the live API: a 6,184-token Ultra answer now finishes with
`finish_reason: "stop"` instead of being cut at `1024` with
`finish_reason: "length"`.

## Features

- **One-command install** — `curl … | bash` downloads the bundle and stores the
  key; no JSON editing required.
- **Native OpenCode 2.x transport** — local endpoint on `127.0.0.1:45731`,
  provider id `gigachat`; no fetch interception.
- **GigaChat-3-Ultra first** — 128k context and 8k output in the model catalog.
- **All six current models** — GigaChat-2, 2-Pro, 2-Max, 3-Lightning, 3-Pro,
  3-Ultra.
- **Tools and agents** — OpenAI `tools` → GigaChat `functions`, single and
  parallel tool calls, streaming tool arguments, recovery of tool calls the
  model writes as plain text.
- **Streaming** — SSE translation with `reasoning_content`, tool deltas and
  usage.
- **Images and audio** — Base64 attachments are uploaded through `/files` and
  passed to GigaChat as attachment ids.
- **Image generation** — the `gigachat_generate_image` tool saves generated
  JPEG files to disk.
- **OAuth and TLS** — token refresh, embedded Russian trusted certificates,
  custom CA bundles, optional SSL verification.
- **Multiple accounts** — key rotation on `401`, `403` and `429`.
- **Per-account queue** — GigaChat allows one in-flight inference request per
  account; the plugin queues instead of triggering false `429`s.

## Requirements

- **OpenCode 2.x** (tested on 2.4.2).
- A **GigaChat authorization key** (`Base64(Client_ID:Client_Secret)`) from
  [Sber Developers](https://developers.sber.ru/portal/products/gigachat).
- Access to `GigaChat-3-Ultra` on your tariff. Ultra is available to
  individuals in the freemium tier; paid corporate tiers may not include it.
- Node.js is **not** required to use the release bundle — it contains the
  plugin and its dependencies.

## Quick install (one command)

Linux, macOS and WSL:

```bash
curl -fsSL https://raw.githubusercontent.com/Widlar/opencode-gigachat-plugin/main/install.sh | bash
```

The installer:

- downloads the latest `gigachat-plugin-v2.js` into
  `~/.config/opencode/plugins/` (or `$XDG_CONFIG_HOME/opencode/plugins`);
- backs up an existing plugin file before replacing it;
- asks for the GigaChat key and stores it in the OpenCode service;
- does **not** edit `opencode.json` — the plugin registers the `gigachat`
  provider automatically.

Then start a new session and choose `gigachat/GigaChat-3-Ultra`.

Non-interactive install:

```bash
curl -fsSL https://raw.githubusercontent.com/Widlar/opencode-gigachat-plugin/main/install.sh \
  | GIGACHAT_CREDENTIALS='<Base64(Client_ID:Client_Secret)>' \
    GIGACHAT_SCOPE='GIGACHAT_API_PERS' bash
```

Install a specific release:

```bash
curl -fsSL https://raw.githubusercontent.com/Widlar/opencode-gigachat-plugin/main/install.sh \
  | bash -s -- --version v1.0.3
```

Other options: `--no-auth`, `--dry-run`, `--plugin-dir DIR`, `--scope SCOPE`.
Show them with:

```bash
curl -fsSL https://raw.githubusercontent.com/Widlar/opencode-gigachat-plugin/main/install.sh | bash -s -- --help
```

### Why no config editing?

When the config has no `gigachat` provider, the plugin adds one itself and
reads `GIGACHAT_CREDENTIALS` from the service environment. That is the fastest
path: one command, no JSON editing.

The trade-off is that `/connect` and a fixed port require a declared provider.
Use the manual installation below if you want those.

## Manual installation

Use this method if you want the provider declared explicitly, `/connect`
support and a stable endpoint on `127.0.0.1:45731`.

### 1. Install the plugin file

Download `gigachat-plugin-v2.js` from the
[latest release](https://github.com/Widlar/opencode-gigachat-plugin/releases/latest)
and copy it into the OpenCode plugins directory:

```bash
mkdir -p "$HOME/.config/opencode/plugins"
cp gigachat-plugin-v2.js "$HOME/.config/opencode/plugins/gigachat-plugin-v2.js"
```

If an older GigaChat plugin is already loaded, remove its entry or replace the
file. Keep your other plugins untouched.

### 2. Declare the provider

Add the provider to `~/.config/opencode/opencode.json` (or `opencode.jsonc`).
The `baseURL` must match the plugin endpoint:

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "gigachat": {
      "name": "GigaChat (Sberbank)",
      "package": "@opencode/ai/providers/openai-compatible",
      "settings": {
        "baseURL": "http://127.0.0.1:45731/v1"
      },
      "models": {
        "GigaChat-3-Ultra": {
          "name": "GigaChat 3 Ultra (Flagship)",
          "limit": { "context": 128000, "output": 8192 },
          "capabilities": {
            "tools": true,
            "input": ["text", "image", "audio"],
            "output": ["text"]
          }
        }
      }
    }
  }
}
```

The plugin merges its full model catalog into this provider, so declaring one
model is enough. You can list more models explicitly if you want to override
names or limits.

### 3. Connect your key

Use the TUI:

```text
/connect → GigaChat (Sberbank)
```

or the CLI:

```bash
opencode auth login gigachat
```

Alternatively, provide the key through the environment (useful for the
background service):

```bash
opencode service set env GIGACHAT_CREDENTIALS "<Base64(Client_ID:Client_Secret)>"
opencode service set env GIGACHAT_SCOPE GIGACHAT_API_PERS
```

### 4. Run Ultra

```bash
opencode run -m gigachat/GigaChat-3-Ultra "Summarize this repository"
```

Or start the TUI and select `gigachat/GigaChat-3-Ultra` in the model picker.

## Authentication

| Scope | Account type |
| --- | --- |
| `GIGACHAT_API_PERS` | Individual |
| `GIGACHAT_API_B2B` | Business |
| `GIGACHAT_API_CORP` | Corporate |

`GIGACHAT_SCOPE` defaults to `GIGACHAT_API_PERS`. The key must be the Base64
authorization key from the Sber cabinet, not a temporary `access_token`.

Credential sources, in priority order:

1. A connection stored by `/connect` or `opencode auth login`.
2. `GIGACHAT_CREDENTIALS` / `GIGACHAT_SCOPE`.
3. Legacy `credentials` / `scope` fields in an existing
   `GigaChat (Sberbank)` provider entry.

## Models

| Model | Context | Output | Input |
| --- | ---: | ---: | --- |
| `GigaChat-2` | 128,000 | 4,096 | text |
| `GigaChat-2-Pro` | 128,000 | 8,192 | text, image, audio |
| `GigaChat-2-Max` | 128,000 | 8,192 | text, image, audio |
| `GigaChat-3-Lightning` | 128,000 | 8,192 | text |
| `GigaChat-3-Pro` | 128,000 | 8,192 | text, image, audio |
| `GigaChat-3-Ultra` | 128,000 | 8,192 | text, image, audio |

`GigaChat-2-Lite` is accepted as an alias and rewritten to `GigaChat-2`.
Older model ids without a generation number are no longer served by Sber.

## Usage

### One-shot CLI

```bash
opencode run -m gigachat/GigaChat-3-Ultra "Write a Python CLI that scans a folder"
```

### Coding agent

```bash
cd my-project
opencode -m gigachat/GigaChat-3-Ultra
```

Ultra can read and edit files, run commands and call MCP tools. Long tool
arguments (large `write` calls, patches, generated code) are no longer truncated
thanks to the 1.0.3 fix.

### Check the model list

```bash
opencode models | grep gigachat
```

## Reasoning

The plugin maps `reasoning_effort` and `thinking.budget_tokens` in two modes:

- **Without tools** — the native `reasoning_effort` field is sent to GigaChat;
  the chain arrives in `reasoning_content` and is passed to the client.
- **With tools** — GigaChat rejects `functions` + `reasoning_effort` with HTTP
  500, so the plugin adds a system instruction asking for step-by-step
  reasoning instead. Agent sessions always send tools, so this is the common
  path.

See [docs/MODEL-VARIANTS.md](docs/MODEL-VARIANTS.md) for client-side examples.

## Images and audio

Image and audio parts are uploaded to GigaChat `/files` and referenced as
attachments. This works on `GigaChat-2-Pro`, `GigaChat-2-Max`,
`GigaChat-3-Pro` and `GigaChat-3-Ultra`; `GigaChat-3-Lightning` is text-only.

The plugin also registers `gigachat_generate_image`:

| Parameter | Required | Description |
| --- | --- | --- |
| `prompt` | yes | What to draw |
| `path` | no | Output `.jpg` path, relative to the session directory |
| `model` | no | GigaChat model, default `GigaChat-2-Max` |

If your tariff does not include generation, GigaChat returns `402` and the tool
reports that reason.

## Multiple accounts

`GIGACHAT_CREDENTIALS` accepts a list separated by `;`, commas or newlines.
For different scopes per account, use `accounts` in the provider settings:

```jsonc
"accounts": [
  { "credentials": "<key1>", "scope": "GIGACHAT_API_PERS" },
  { "credentials": "<key2>", "scope": "GIGACHAT_API_B2B" }
]
```

On `401`, `403` or `429` the plugin cools the current account for one minute,
switches to the next one and retries the request once. Tokens are cached per
account. `402 Payment Required` does not rotate: it is a tariff restriction,
not an account quota.

## Configuration reference

| Variable | Purpose |
| --- | --- |
| `GIGACHAT_CREDENTIALS` | `Base64(Client_ID:Client_Secret)`; multiple keys separated by `;`, comma or newline |
| `GIGACHAT_SCOPE` | `GIGACHAT_API_PERS`, `GIGACHAT_API_B2B` or `GIGACHAT_API_CORP` |
| `GIGACHAT_API_URL` | Override the API base URL (`https://api.giga.chat/v1` by default) |
| `GIGACHAT_OAUTH_URL` | Override the OAuth endpoint |
| `GIGACHAT_ENDPOINT_PORT` | Local endpoint port; must match the provider `baseURL` |
| `GIGACHAT_MAX_CONCURRENCY` | In-flight requests per account, default `1` |
| `GIGACHAT_VERIFY_SSL` | `false` disables TLS verification (diagnostics only) |
| `GIGACHAT_CA_BUNDLE_FILE` | Path to a custom PEM CA bundle |
| `GIGACHAT_DEBUG` | `true` enables plugin debug logging |

The `baseURL` in the provider config is the **local** endpoint. Use
`GIGACHAT_API_URL` to point the plugin at a corporate proxy.

## TLS and corporate proxies

TLS verification is enabled by default and uses the embedded Russian trusted
certificates from the Ministry of Digital Development. To use your own bundle:

```bash
export GIGACHAT_CA_BUNDLE_FILE="$HOME/.config/opencode/certs/russian_trusted_root_ca.pem"
```

If the bundle includes a corporate proxy CA, add it to the same PEM file. Avoid
`GIGACHAT_VERIFY_SSL=false` outside temporary diagnostics.

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `401` / `403` | Wrong key, wrong scope, or Ultra not on your tariff | Re-run `/connect`; check `GIGACHAT_SCOPE`; verify Ultra access in the Sber cabinet |
| `402` | Operation not included in the tariff | Use another model/tool or upgrade the tariff |
| `429` | Another process uses the same key, or account limit | Wait; the plugin retries once; use multiple accounts or raise `GIGACHAT_MAX_CONCURRENCY` on paid tiers |
| Answers stop mid-sentence; tool JSON is incomplete | Old plugin capped output at 1024 tokens | Install **1.0.3 or newer** |
| Ultra is missing from the model picker | Provider config not loaded, or plugin not loaded | `opencode models \| grep gigachat`; check the plugin path and `baseURL` |
| `EADDRINUSE` on `45731` | Another OpenCode instance owns the endpoint | Set `GIGACHAT_ENDPOINT_PORT` and update `baseURL` accordingly |
| TLS certificate error | Corporate proxy or missing CA | Set `GIGACHAT_CA_BUNDLE_FILE` |
| Tools not executed | Model wrote a tool call as text | Update to the latest release; text tool calls are recovered automatically |

Logs:

```bash
opencode --print-logs
```

Server log: `~/.local/share/opencode/log/opencode.log`.

## Development

```bash
git clone https://github.com/Widlar/opencode-gigachat-plugin.git
cd opencode-gigachat-plugin
npm ci

npm run build:release:v2   # dist/gigachat-plugin-v2.js
npm test                   # unit tests
npm run test:release:v2    # smoke-test the bundle without node_modules
```

Requirements for development: Node.js 20.19+ (Vitest 4 / Vite 8). The release
bundle targets Node 18+.

| Output | Purpose |
| --- | --- |
| `dist/gigachat-plugin-v2.js` | Installable OpenCode 2.x bundle |
| `dist/gigachat-plugin.js` | Legacy V1 bundle |
| `dist/index.js` | Development entry point (needs `dist/` modules and npm deps) |

Project layout:

```text
src/
  plugin/        request/response translation, tools, SSE, errors
  v2/            OpenCode 2.x endpoint, provider, models, runtime
  gigacode/      auth, TLS, certificates, logger
docs/            configuration, V2 transport, API notes
scripts/         release builds and bundle checks
```

## Releases

Each release ships two prebuilt files:

- `gigachat-plugin-v2.js` — recommended for OpenCode 2.x;
- `gigachat-plugin.js` — legacy V1 bundle.

Latest release:
<https://github.com/Widlar/opencode-gigachat-plugin/releases/latest>

To build the same assets locally:

```bash
npm run build:release
npm run build:release:v2
```

## Acknowledgements

This project builds on the work of:

- **[Makh2/opencode-gigachat-plugin](https://github.com/Makh2/opencode-gigachat-plugin)** —
  the upstream OpenCode V2 implementation, transport, translations and tests.
- **[Overman775/opencode-gigachat-plugin](https://github.com/Overman775/opencode-gigachat-plugin)** —
  the original GigaChat / GigaCode plugin and its documentation.

Thanks to Sber for the GigaChat API and to the OpenCode team for the plugin and
provider APIs.

## License

[MIT](LICENSE). Original copyright notices are preserved in the source and in
the bundled license headers.
