# Privacy Policy — damas

Last updated: 2026-12-26

damas is a local draughts (checkers) game for the terminal, browser and
native CLI. This policy describes what data damas processes, what it sends
anywhere, and what it never does.

## In short

- damas has no accounts, no analytics, no telemetry and no tracking.
- damas does not collect, sell or share personal data.
- The only network requests damas itself makes are the optional LLM
  move requests described below, sent only when you configure an LLM
  opponent, and only to the provider you selected.
- The local provider (Ollama) runs entirely on your own machine.

## Data processed locally

When you play damas, the following stays on your machine:

- Your `config.json`: the player setup (human, minimax engine or LLM),
  the rule variant (Spanish damas or English draughts), and — for LLM
  players — the provider name and model name. API keys are **never**
  stored in `config.json` (see "Credentials" below).
- The current game state (board position and legal moves), kept in
  memory while you play.

The web UI (`damas web`) serves on the loopback address
(`http://127.0.0.1:8080`) by default. The static browser (WASM) build has
no backend and LLM play is disabled there, so no credentials are ever
handled by a hosted page.

## Optional LLM opponents

An LLM player is off unless you configure one (`"type": "llm"` in
`config.json`, `--provider <name>`, or the "LLM move" action in the web
UI). When active, damas asks a chat model to pick the next move. This is
the only feature that leaves your machine (except Ollama, below).

### Supported providers

damas auto-detects the first configured provider in this order, or uses
the one you select explicitly:

| Provider | Credential environment variable |
|---|---|
| Groq | `GROQ_API_KEY` |
| OpenAI | `OPENAI_API_KEY` |
| DeepSeek | `DEEPSEEK_API_KEY` |
| Mistral | `MISTRAL_API_KEY` |
| Together AI | `TOGETHER_API_KEY` |
| Fireworks AI | `FIREWORKS_API_KEY` |
| xAI | `XAI_API_KEY` |
| Cerebras | `CEREBRAS_API_KEY` |
| OpenRouter | `OPENROUTER_API_KEY` |
| Perplexity | `PERPLEXITY_API_KEY` |
| SambaNova | `SAMBANOVA_API_KEY` |
| DeepInfra | `DEEPINFRA_API_KEY` |
| GitHub Models | `GITHUB_TOKEN` |
| Ollama (local) | none — runs on your machine |

### Credentials

- Keys are read from your process environment at runtime, held in memory
  only, and sent solely as an `Authorization: Bearer` header to the API
  endpoint of the provider you selected, over HTTPS.
- damas never writes your key to disk, never logs it, and never sends it
  to anyone else. Setting, rotating or revoking a key is done in your
  provider account and your shell environment, not in damas.
- An empty environment variable is treated as unset during
  auto-detection.

### Data sent to the provider

For each LLM turn, damas sends the selected provider:

- The board position as a 64-character ASCII diagram and a numbered list
  of the legal moves (the model replies with a move number only).
- The model name from your configuration and a fixed system instruction.
- On a retry, a short note describing why the previous reply was not
  usable.

damas sends no name, account identifier or other personal data: a game
position is the whole payload. As with any HTTPS request, the provider
necessarily receives standard connection metadata (such as your source
IP address, timestamps and request headers) and may log the request
under its own policies.

The provider's reply (its reasoning text and chosen move number) is
received by damas and used to apply the move; damas keeps no server-side
copy of prompts or replies.

### Persistence, sharing, retention and deletion

- **Sharing:** the game data above goes only to the provider you
  selected (or to your local Ollama instance). damas does not share it
  with the damas author or any third party.
- **Retention and deletion:** damas retains nothing after the request
  completes. How long the provider keeps request logs, and how you
  exercise deletion or export rights, is governed solely by that
  provider's own privacy policy and your account settings with it —
  damas cannot delete data held by a provider. Review the provider's
  policy before enabling an LLM player.
- **Ollama:** requests go to `http://localhost:11434` on your own
  machine, with no credential. Retention is entirely under your local
  Ollama configuration.

## Distribution channels

Binaries are downloaded from GitHub Releases. GitHub may process
standard download/request metadata (such as IP address) under GitHub's
own privacy policy; damas receives none of it.

## Changes to this policy

If this policy changes, the updated version will be published at this
URL with a new "Last updated" date.

## Contact

Questions about this policy: open an issue at
https://github.com/vmvarela/damas/issues
