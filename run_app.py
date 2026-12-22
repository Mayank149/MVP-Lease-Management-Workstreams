"""Single-command launcher for the Northstar Workplace & Lease Context App.

Automatically installs frontend dependencies (first run), builds the React
UI into frontend/dist when missing (or with --rebuild), and starts the
FastAPI server serving both the API and the React UI on http://127.0.0.1:8000.

Usage:
    python run_app.py
    python run_app.py --rebuild
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
FRONTEND_DIR = ROOT / "frontend"
DIST_INDEX = FRONTEND_DIR / "dist" / "index.html"
BACKEND_SCRIPT = ROOT / "ws4_agents_search" / "scripts" / "web_trial_agent.py"


def _run(cmd: list[str], cwd: Path) -> None:
    print(f"[run_app] Running: {' '.join(cmd)} (cwd={cwd})")
    subprocess.run(cmd, cwd=str(cwd), check=True)


def ensure_frontend_built(rebuild: bool = False) -> None:
    if not FRONTEND_DIR.is_dir():
        raise RuntimeError(f"Missing frontend directory: {FRONTEND_DIR}")

    npm_bin = shutil.which("npm")
    if not npm_bin:
        raise RuntimeError("Node.js / npm is not installed or not in PATH.")

    node_modules = FRONTEND_DIR / "node_modules"
    if not node_modules.is_dir():
        _run([npm_bin, "install"], FRONTEND_DIR)

    if rebuild or not DIST_INDEX.is_file():
        _run([npm_bin, "run", "build"], FRONTEND_DIR)


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & launch the Northstar Context Layer App")
    parser.add_argument("--rebuild", action="store_true", help="Force rebuilding frontend/dist before starting")
    parser.add_argument("--skip-build", action="store_true", help="Skip frontend build check")
    args = parser.parse_args()

    if not args.skip_build:
        ensure_frontend_built(rebuild=args.rebuild)

    host = os.getenv("WS4_WEB_HOST", "127.0.0.1")
    port = os.getenv("WS4_WEB_PORT", "8000")
    print(f"[run_app] Starting Northstar Context Layer App at http://{host}:{port}")
    subprocess.run([sys.executable, str(BACKEND_SCRIPT)], cwd=str(ROOT), check=True)


if __name__ == "__main__":
    main()
