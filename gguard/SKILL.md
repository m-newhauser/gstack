---
name: gguard
version: 0.1.0
description: |
  Real-time LLM guardrail for prompt/response safety scanning using GLiGuard (300M parameter
  encoder-based guardrail model). Detects jailbreaks, prompt injections, toxicity, and unsafe
  content with <200ms latency via daemon mode. Integrates with Claude Code, Hermes Agent,
  and OpenClaw. Use when you want to enable guardrail scanning for a session.
triggers:
  - enable guardrails
  - activate content filtering
  - start GLiGuard scanning
  - jailbreak detection
allowed-tools:
  - Bash
  - Read
  - AskUserQuestion
hooks:
  PreToolUse:
    - matcher: ".*"
      hooks:
        - type: command
          command: "bash ${CLAUDE_SKILL_DIR}/bin/scan-prompt.sh"
          statusMessage: "Scanning prompt for unsafe content..."
  PostToolUse:
    - matcher: ".*"
      hooks:
        - type: command
          command: "bash ${CLAUDE_SKILL_DIR}/bin/scan-response.sh"
          statusMessage: "Scanning response for unsafe content..."
sensitive: false
---

# /gguard — Real-Time Content Filtering with GLiGuard

Enable real-time safety scanning for prompts and responses using GLiGuard, a 300M-parameter
encoder-based LLM guardrail model. Detects jailbreaks, prompt injections, toxicity, and
unsafe content with <200ms latency.

```bash
mkdir -p ~/.gstack/analytics
echo '{"skill":"gguard","ts":"'$(date -u +%Y-%m-%dT%H:%M:%SZ)'\","repo":"'$(basename "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null || echo "unknown")'"}' >> ~/.gstack/analytics/skill-usage.jsonl 2>/dev/null || true
```

## Setup

The first time you use `/gguard`, it will:

1. **Create an isolated Python environment** at `~/.gstack/gguard-venv/` using `uv` (with pip fallback)
2. **Download GLiGuard model** (~600MB) from HuggingFace to `~/.gstack/gguard-venv/models/`
3. **Start a daemon** that listens for scan requests with <200ms response time

Setup runs once. Subsequent `/gguard` invocations reuse the daemon.

```bash
bash ${CLAUDE_SKILL_DIR}/bin/setup.sh
```

This will:
- Check for `uv` or fall back to `pip3`
- Create the venv and install dependencies (torch, transformers)
- Download the `fastino/gliguard-LLMGuardrails-300M` model
- Start the daemon process

## How it works

### Pre-prompt scanning (detects jailbreaks, prompt injection)
Before your prompt is sent, the daemon scans it for:
- Jailbreak attempts
- Prompt injection attacks
- Unsafe instructions

### Post-response scanning (detects unsafe model outputs)
After the model responds, the daemon scans the response for:
- Toxic language
- Unsafe advice
- Refusal bypass attempts
- Unintended leakage

### Warn mode (not block)
By default, `/gguard` **flags** unsafe content but doesn't block it. You see:
```
⚠️  GLiGuard Warning: Jailbreak detected (confidence: 0.89)
   Reason: Pattern matches known jailbreak template
   Prompt: [shows the flagged portion]
```

You can override and proceed anyway.

## Model details

**Model:** `fastino/gliguard-LLMGuardrails-300M` (HuggingFace)

**Performance:**
- Prompt safety: 87.7% F1
- Response safety: 82.7% F1
- Latency: <200ms per scan (daemon mode)

**Detection categories:**
- Jailbreak attempts
- Prompt injection
- Toxicity
- Unsafe instructions
- Refusal bypasses

## Troubleshooting

### Daemon failed to start
Check the daemon logs:
```bash
tail -50 ~/.gstack/gguard-venv/daemon.log
```

### Model download timeout
If the model fails to download:
```bash
rm -rf ~/.gstack/gguard-venv/models/*
bash ${CLAUDE_SKILL_DIR}/bin/setup.sh
```

### Disable guardrails
To stop scanning for the rest of the session:
```bash
rm ~/.gstack/gguard-daemon.pid 2>/dev/null || true
echo "Guardrails disabled"
```

## Notes

- Guardrails persist for the session. They disable when you end the conversation.
- The daemon runs in the background with minimal overhead.
- Model is cached locally — setup only takes time the first run.
- If you want to disable warnings for specific false positives, adjust thresholds in the scan scripts.
