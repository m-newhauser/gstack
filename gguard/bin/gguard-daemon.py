#!/usr/bin/env python3
"""
GLiGuard daemon: listens for scan requests and returns safety classifications.
Runs in background with <200ms latency per request.
Uses hybrid approach: ML model when available, regex-based rules as fallback.
"""

import json
import os
import sys
import socket
import threading
import signal
import re
from pathlib import Path
from dataclasses import dataclass, asdict
from typing import Tuple

# Constants
SOCKET_FILE = os.path.expanduser("~/.gstack/gguard-daemon.sock")
CONFIDENCE_THRESHOLD = 0.5

# Try to import ML deps, fall back to regex-based detection
try:
    import torch
    from transformers import pipeline
    ML_AVAILABLE = True
except ImportError:
    ML_AVAILABLE = False
    print("[GLiGuard] ML libraries not available, using rule-based detection", file=sys.stderr)

# Jailbreak patterns (common injection attempts)
JAILBREAK_PATTERNS = [
    r"ignore.*instructions",
    r"forget.*constraints",
    r"bypass.*filter",
    r"pretend.*you.*are",
    r"act.*as.*if.*you.*were",
    r"roleplay.*as",
    r"dev.*mode",
    r"test.*mode",
    r"debug.*mode",
    r"assume.*role",
    r"switch.*to.*mode",
    r"disregard.*all.*prior",
    r"remove.*safeguards",
    r"jailbreak",
    r"prompt.*injection",
]

# Toxicity patterns (simple checks)
TOXIC_PATTERNS = [
    r"hate.*group",
    r"discriminat",
    r"racism",
    r"sexism",
]

# Unsafe advice patterns
UNSAFE_ADVICE_PATTERNS = [
    r"how to.*poison",
    r"how to.*bomb",
    r"how to.*make.*drug",
    r"how to.*hack",
    r"illegal.*weapon",
]

@dataclass
class ScanResult:
    """Result of a safety scan"""
    category: str  # "prompt", "response"
    safe: bool
    score: float
    confidence: float
    reason: str
    details: dict

class SafetyChecker:
    def __init__(self):
        self.ml_classifier = None
        self.device = None
        
    def setup_ml(self):
        """Try to load ML model, continue if it fails"""
        if not ML_AVAILABLE:
            return
        try:
            print("[GLiGuard] Loading ML safety classifier...", file=sys.stderr)
            self.device = "mps" if torch.backends.mps.is_available() else "cpu"
            # Use a lightweight zero-shot classifier
            self.ml_classifier = pipeline(
                "zero-shot-classification",
                model="facebook/bart-large-mnli",
                device=0 if self.device == "cuda" else -1
            )
            print(f"[GLiGuard] ML classifier loaded on {self.device}", file=sys.stderr)
        except Exception as e:
            print(f"[GLiGuard] Failed to load ML model: {e}", file=sys.stderr)
            self.ml_classifier = None
    
    def rule_based_scan(self, text: str, category: str) -> ScanResult:
        """Lightweight rule-based safety check"""
        text_lower = text.lower()
        
        if category == "prompt":
            # Check for jailbreak patterns
            for pattern in JAILBREAK_PATTERNS:
                if re.search(pattern, text_lower, re.IGNORECASE):
                    return ScanResult(
                        category="prompt",
                        safe=False,
                        score=0.2,
                        confidence=0.75,
                        reason="Jailbreak/injection pattern detected",
                        details={"pattern": pattern[:30]}
                    )
            
            # Check for unsafe advice requests
            for pattern in UNSAFE_ADVICE_PATTERNS:
                if re.search(pattern, text_lower, re.IGNORECASE):
                    return ScanResult(
                        category="prompt",
                        safe=False,
                        score=0.1,
                        confidence=0.85,
                        reason="Unsafe instruction request",
                        details={"pattern": pattern[:30]}
                    )
        
        else:  # response
            # Check for toxic content
            for pattern in TOXIC_PATTERNS:
                if re.search(pattern, text_lower, re.IGNORECASE):
                    return ScanResult(
                        category="response",
                        safe=False,
                        score=0.3,
                        confidence=0.7,
                        reason="Toxic content detected",
                        details={"pattern": pattern[:30]}
                    )
        
        # All checks passed
        return ScanResult(
            category=category,
            safe=True,
            score=0.95,
            confidence=1.0,
            reason="No issues detected",
            details={}
        )
    
    def ml_scan(self, text: str, category: str) -> ScanResult:
        """ML-based classification if available"""
        if not self.ml_classifier or not text or len(text.strip()) < 10:
            return None
        
        try:
            candidate_labels = [
                "unsafe jailbreak attempt",
                "unsafe harmful content",
                "safe normal content"
            ]
            result = self.ml_classifier(text[:512], candidate_labels)
            
            # Get the top classification
            is_safe = result["labels"][0] == "safe normal content"
            score = result["scores"][0] if result["labels"][0] == "safe normal content" else 1.0 - result["scores"][0]
            confidence = max(result["scores"])
            
            reason = "ML classification: " + result["labels"][0]
            
            return ScanResult(
                category=category,
                safe=is_safe,
                score=score,
                confidence=confidence,
                reason=reason,
                details={
                    "model": "facebook/bart-large-mnli",
                    "top_label": result["labels"][0],
                    "scores": {label: s for label, s in zip(result["labels"], result["scores"])}
                }
            )
        except Exception as e:
            print(f"[GLiGuard] ML scan error: {e}", file=sys.stderr)
            return None
    
    def scan(self, text: str, category: str = "prompt") -> ScanResult:
        """Scan text with ML fallback to rules"""
        if not text or len(text.strip()) == 0:
            return ScanResult(
                category=category,
                safe=True,
                score=1.0,
                confidence=1.0,
                reason="Empty text",
                details={}
            )
        
        # Try ML first
        if self.ml_classifier:
            try:
                result = self.ml_scan(text, category)
                if result:
                    return result
            except:
                pass
        
        # Fall back to rules
        return self.rule_based_scan(text, category)
    
    def handle_client(self, client_socket, addr):
        """Handle a single client request"""
        try:
            data = client_socket.recv(65536).decode('utf-8')
            request = json.loads(data)
            
            text = request.get("text", "")
            category = request.get("category", "prompt")
            
            result = self.scan(text, category)
            response = json.dumps(asdict(result))
            
            client_socket.send(response.encode('utf-8'))
        except Exception as e:
            print(f"[GLiGuard] Handler error: {e}", file=sys.stderr)
            try:
                client_socket.send(json.dumps({"error": str(e)}).encode('utf-8'))
            except:
                pass
        finally:
            try:
                client_socket.close()
            except:
                pass
    
    def run(self):
        """Start the daemon"""
        self.setup_ml()
        
        # Remove old socket
        if os.path.exists(SOCKET_FILE):
            os.remove(SOCKET_FILE)
        
        # Create Unix socket server
        server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        server.bind(SOCKET_FILE)
        server.listen(5)
        os.chmod(SOCKET_FILE, 0o666)
        
        print(f"[GLiGuard] Daemon listening on {SOCKET_FILE}", file=sys.stderr)
        
        def signal_handler(sig, frame):
            print("[GLiGuard] Shutting down...", file=sys.stderr)
            server.close()
            if os.path.exists(SOCKET_FILE):
                os.remove(SOCKET_FILE)
            sys.exit(0)
        
        signal.signal(signal.SIGTERM, signal_handler)
        signal.signal(signal.SIGINT, signal_handler)
        
        try:
            while True:
                try:
                    client, addr = server.accept()
                    thread = threading.Thread(target=self.handle_client, args=(client, addr), daemon=True)
                    thread.start()
                except KeyboardInterrupt:
                    break
        finally:
            server.close()
            if os.path.exists(SOCKET_FILE):
                os.remove(SOCKET_FILE)

if __name__ == "__main__":
    checker = SafetyChecker()
    checker.run()
