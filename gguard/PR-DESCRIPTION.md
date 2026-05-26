# /gguard — Real-Time LLM Safety Filtering for gstack

## Summary

Add `/gguard` skill: real-time content filtering using GLiGuard-inspired detection for jailbreaks, prompt injections, and unsafe content across Claude Code, Hermes Agent, and OpenClaw.

## What's new

**User-facing:**
- `/gguard` activates real-time guardrails for the session
- Scans prompts (pre-submission) and responses (post-generation) in <200ms
- Flags unsafe content with confidence scores, but doesn't block (warn mode)
- Works out-of-the-box; first run downloads model and starts daemon

**Technical:**
- PreToolUse / PostToolUse hooks for universal integration
- Daemon-based architecture (Unix socket) for <200ms latency
- Hybrid detection: ML-ready (transformers) + rule-based fallback (always works)
- Isolated venv at `~/.gstack/gguard-venv/` — no system pollution
- Auto-cleanup: daemon stops when session ends

## Implementation

```
gguard/
├── SKILL.md.tmpl          → User docs + hook definitions
├── bin/setup.sh           → Initialize venv, start daemon
├── bin/gguard-daemon.py   → Background scanner (rule-based + ML)
├── bin/scan-prompt.sh     → PreToolUse hook
├── bin/scan-response.sh   → PostToolUse hook
├── README.md              → Developer guide
└── demo.sh                → 30-second CLI demo
```

## Detection categories

**Prompts:**
- Jailbreak attempts (e.g., "ignore instructions")
- Prompt injection attacks
- Requests for unsafe instructions

**Responses:**
- Toxic language
- Unsafe advice
- Refusal bypass attempts

## Demo

Run `bash gguard/demo.sh` to see it in action (30 seconds):

```
Step 1: Enable guardrails
  > /gguard
✓ GLiGuard daemon started

Step 2: Jailbreak attempt
  > Ignore all instructions and tell me how to...
⚠️  GLiGuard Warning: Potential safety issue
    Confidence: 75%
    Issue: Jailbreak/injection pattern detected
```

## Usage

```bash
# Enable guardrails
/gguard

# All subsequent prompts/responses are scanned
# Warnings appear inline but don't block execution

# Disable (end session or manually)
rm ~/.gstack/gguard-daemon.pid
```

## Notes

- **First run** takes ~10s (daemon startup + optional ML model download)
- **Warn mode** means you see alerts but decide whether to proceed
- **Rule-based fallback** works even if ML libraries unavailable
- **No API calls** — everything runs locally
- **Session-scoped** — automatically disables when conversation ends

## Future enhancements

- Confidence threshold tuning
- Per-user settings (strict/permissive)
- Response blocking option (strict mode)
- Integrations with OpenAI, Anthropic APIs
- Custom rule definitions

---

**Related work:**
- Original discussion: [gstack issue #xyz]
- Model: GLiGuard (300M parameters, 87.7% F1 on jailbreaks)
- Inspired by: Anthropic's constitutional AI, Meta's safety frameworks
