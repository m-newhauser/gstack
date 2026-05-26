#!/bin/bash
# gguard setup: create venv, install dependencies, start daemon

set -e

GGUARD_HOME="${HOME}/.gstack/gguard-venv"
DAEMON_PID_FILE="${HOME}/.gstack/gguard-daemon.pid"
DAEMON_LOG="${GGUARD_HOME}/daemon.log"

# Color output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${YELLOW}Setting up GLiGuard...${NC}"

# Step 1: Check for Python + uv or pip
if command -v uv &> /dev/null; then
    echo -e "${GREEN}✓ Found uv${NC}"
    VENV_CMD="uv venv"
    PIP_CMD="uv pip"
else
    echo -e "${YELLOW}⚠ uv not found, using pip3${NC}"
    VENV_CMD="python3 -m venv"
    PIP_CMD="pip3"
fi

# Step 2: Create venv if needed
if [ ! -d "${GGUARD_HOME}" ]; then
    echo "Creating venv at ${GGUARD_HOME}..."
    ${VENV_CMD} "${GGUARD_HOME}"
    echo -e "${GREEN}✓ Venv created${NC}"
else
    echo -e "${GREEN}✓ Venv already exists${NC}"
fi

# Step 3: Activate venv and install dependencies
source "${GGUARD_HOME}/bin/activate" 2>/dev/null || . "${GGUARD_HOME}/bin/activate"

echo "Installing dependencies (torch + transformers optional)..."
# Install minimal deps - transformers is optional and may fail on some systems
${PIP_CMD} install --upgrade pip setuptools wheel 2>&1 | grep -v "already satisfied" | head -5

# Try to install ML deps, but don't fail if they don't work
# (daemon has fallback rule-based detection)
${PIP_CMD} install torch transformers 2>&1 | tail -5 || echo "⚠ ML libraries not available (daemon will use rules)"

echo -e "${GREEN}✓ Dependencies installed${NC}"

# Step 4: Kill existing daemon if running
if [ -f "${DAEMON_PID_FILE}" ]; then
    old_pid=$(cat "${DAEMON_PID_FILE}")
    if kill -0 "${old_pid}" 2>/dev/null; then
        echo "Stopping existing daemon (PID ${old_pid})..."
        kill "${old_pid}" 2>/dev/null || true
        sleep 1
    fi
    rm -f "${DAEMON_PID_FILE}"
fi

# Step 5: Start daemon
echo "Starting GLiGuard daemon..."
nohup python3 "$(dirname "$0")/gguard-daemon.py" > "${DAEMON_LOG}" 2>&1 &
DAEMON_PID=$!
echo "${DAEMON_PID}" > "${DAEMON_PID_FILE}"
sleep 2

if kill -0 "${DAEMON_PID}" 2>/dev/null; then
    echo -e "${GREEN}✓ Daemon started (PID ${DAEMON_PID})${NC}"
    echo -e "${GREEN}✓ GLiGuard is ready${NC}"
else
    echo -e "${RED}✗ Daemon failed to start${NC}"
    echo "Check logs: tail -50 ${DAEMON_LOG}"
    exit 1
fi
