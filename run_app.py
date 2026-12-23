"""Single-command launcher for the Lease Management App.

Automatically installs frontend dependencies (first run), rebuilds the React
UI into frontend/dist whenever frontend source files are newer than the last
build (or when --rebuild is passed), and starts the FastAPI server serving
both the API and the React UI on http://127.0.0.1:8000.

Usage:
    python run_app.py
    python run_app.py --rebuild
    python run_app.py --skip-build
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

_WATCH_FILES = (
    "index.html",
    "package.json",
    "tailwind.config.js",
    "postcss.config.cjs",
    "tsconfig.json",
    "vite.config.ts",
)


def _run(cmd: list[str], cwd: Path) -> None:
    print(f"[run_app] Running: {' '.join(cmd)} (cwd={cwd})")
    subprocess.run(cmd, cwd=str(cwd), check=True)


def _is_frontend_stale() -> bool:
    """Return True if dist/index.html is missing or older than any frontend source/config file."""
    if not DIST_INDEX.is_file():
        return True
    dist_mtime = DIST_INDEX.stat().st_mtime

    for rel in _WATCH_FILES:
        p = FRONTEND_DIR / rel
        if p.is_file() and p.stat().st_mtime > dist_mtime:
            return True

    src_dir = FRONTEND_DIR / "src"
    if src_dir.is_dir():
        for p in src_dir.rglob("*"):
            if p.is_file() and p.stat().st_mtime > dist_mtime:
                return True

    return False


def ensure_frontend_built(rebuild: bool = False) -> None:
    if not FRONTEND_DIR.is_dir():
        raise RuntimeError(f"Missing frontend directory: {FRONTEND_DIR}")

    npm_bin = shutil.which("npm")
    if not npm_bin:
        raise RuntimeError("Node.js / npm is not installed or not in PATH.")

    node_modules = FRONTEND_DIR / "node_modules"
    if not node_modules.is_dir():
        _run([npm_bin, "install"], FRONTEND_DIR)

    if rebuild or _is_frontend_stale():
        reason = "forced via --rebuild" if rebuild else "frontend sources changed"
        print(f"[run_app] Rebuilding frontend/dist ({reason})...")
        _run([npm_bin, "run", "build"], FRONTEND_DIR)
    else:
        print("[run_app] frontend/dist is up to date.")


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & launch the Lease Management App")
    parser.add_argument("--rebuild", action="store_true", help="Force rebuilding frontend/dist before starting")
    parser.add_argument("--skip-build", action="store_true", help="Skip frontend build check")
    args = parser.parse_args()

    if not args.skip_build:
        ensure_frontend_built(rebuild=args.rebuild)

    host = os.getenv("WS4_WEB_HOST", "127.0.0.1")
    port = os.getenv("WS4_WEB_PORT", "8000")
    print(f"[run_app] Starting Lease Management App at http://{host}:{port}")
    subprocess.run([sys.executable, str(BACKEND_SCRIPT)], cwd=str(ROOT), check=True)


if __name__ == "__main__":
    main()
