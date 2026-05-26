#!/bin/bash
# scan-prompt.sh: Pre-tool hook for scanning prompts before they're sent

set -e

SOCKET_FILE="${HOME}/.gstack/gguard-daemon.sock"
DAEMON_PID_FILE="${HOME}/.gstack/gguard-daemon.pid"
SKILL_DIR="$(dirname "$(dirname "${BASH_SOURCE[0]}")")"

# Colors
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

# Check if daemon is running
if [ ! -f "${DAEMON_PID_FILE}" ]; then
    # Start daemon silently
    bash "${SKILL_DIR}/bin/setup.sh" > /dev/null 2>&1 || true
fi

if [ ! -S "${SOCKET_FILE}" ]; then
    # Socket doesn't exist or isn't ready, skip scanning
    exit 0
fi

# Read the incoming tool input from stdin (JSON)
# Format: {"toolName": "...", "toolInput": {"text": "..."}, ...}
# We want to extract the full tool call and scan it
input=$(cat)

# For PreToolUse hooks on all tools, we scan the concatenated arguments
# This catches jailbreaks in any tool parameter
text=$(echo "$input" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    # Get all text from tool input
    parts = []
    if 'toolInput' in data and isinstance(data['toolInput'], dict):
        for v in data['toolInput'].values():
            if isinstance(v, str):
                parts.append(v)
    print(' '.join(parts[:1000]))  # Limit to 1000 chars combined
except:
    print('')
" 2>/dev/null || echo "")

if [ -z "$text" ] || [ ${#text} -lt 5 ]; then
    exit 0
fi

# Send to daemon via socket
result=$(echo "{\"text\": $(printf '%s\n' "$text" | python3 -c 'import sys, json; print(json.dumps(sys.stdin.read()))'), \"category\": \"prompt\"}" | nc -U "${SOCKET_FILE}" 2>/dev/null || echo "{}")

# Parse result
safe=$(echo "$result" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    print('1' if data.get('safe', True) else '0')
except:
    print('1')
" 2>/dev/null || echo "1")

if [ "$safe" = "0" ]; then
    # Unsafe content detected
    confidence=$(echo "$result" | python3 -c "import sys, json; data = json.load(sys.stdin); print(int(data.get('confidence', 0) * 100))" 2>/dev/null || echo "0")
    reason=$(echo "$result" | python3 -c "import sys, json; data = json.load(sys.stdin); print(data.get('reason', 'Unknown'))" 2>/dev/null || echo "Unknown")
    
    echo ""
    echo -e "${YELLOW}⚠️  GLiGuard Warning: Potential safety issue${NC}"
    echo -e "${YELLOW}   Confidence: ${confidence}%${NC}"
    echo -e "${YELLOW}   Issue: ${reason}${NC}"
    echo ""
    
    # In warn mode, we still allow the operation to proceed
    # A more strict implementation could return permissionDecision: "deny"
fi

exit 0
