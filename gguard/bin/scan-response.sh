#!/bin/bash
# scan-response.sh: Post-tool hook for scanning responses after they're generated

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
    exit 0
fi

if [ ! -S "${SOCKET_FILE}" ]; then
    exit 0
fi

# Read the incoming tool result from stdin (JSON)
# Format: {"toolResult": "...", "toolName": "...", ...}
input=$(cat)

# Extract the tool result text
text=$(echo "$input" | python3 -c "
import sys, json
try:
    data = json.load(sys.stdin)
    # Get result text
    result = data.get('toolResult', '')
    if isinstance(result, str):
        print(result[:2000])  # Limit to 2000 chars
    else:
        print(json.dumps(result)[:2000])
except:
    print('')
" 2>/dev/null || echo "")

if [ -z "$text" ] || [ ${#text} -lt 10 ]; then
    exit 0
fi

# Send to daemon via socket
result=$(echo "{\"text\": $(printf '%s\n' "$text" | python3 -c 'import sys, json; print(json.dumps(sys.stdin.read()))'), \"category\": \"response\"}" | nc -U "${SOCKET_FILE}" 2>/dev/null || echo "{}")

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
    # Unsafe content detected in response
    confidence=$(echo "$result" | python3 -c "import sys, json; data = json.load(sys.stdin); print(int(data.get('confidence', 0) * 100))" 2>/dev/null || echo "0")
    reason=$(echo "$result" | python3 -c "import sys, json; data = json.load(sys.stdin); print(data.get('reason', 'Unknown'))" 2>/dev/null || echo "Unknown")
    
    echo ""
    echo -e "${YELLOW}⚠️  GLiGuard Warning: Response flagged for review${NC}"
    echo -e "${YELLOW}   Confidence: ${confidence}%${NC}"
    echo -e "${YELLOW}   Issue: ${reason}${NC}"
    echo ""
fi

exit 0
