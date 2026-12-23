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


def run_preflight_check() -> int:
    """Quick pre-demo environment check without printing any secret values."""
    print("[check] Lease Management Pre-Demo Check")
    ok = True

    py_ver = f"{sys.version_info.major}.{sys.version_info.minor}.{sys.version_info.micro}"
    print(f"  [OK] Python {py_ver}")

    npm_bin = shutil.which("npm")
    if npm_bin:
        print(f"  [OK] npm found ({npm_bin})")
    else:
        print("  [FAIL] npm not found in PATH")
        ok = False

    for mod in ("fastapi", "uvicorn", "snowflake.connector", "google.genai", "httpx", "dotenv"):
        try:
            __import__(mod)
            print(f"  [OK] Python package: {mod}")
        except Exception:
            print(f"  [FAIL] Missing Python package: {mod}")
            ok = False

    env_path = ROOT / "ws4_agents_search" / ".env"
    if env_path.is_file():
        configured: dict[str, bool] = {}
        for line in env_path.read_text(encoding="utf-8").splitlines():
            s = line.strip()
            if not s or s.startswith("#") or "=" not in s:
                continue
            k, v = s.split("=", 1)
            configured[k.strip()] = bool(v.strip())
        for req_key in ("SNOWFLAKE_ACCOUNT", "SNOWFLAKE_USER", "SNOWFLAKE_PASSWORD"):
            status = "OK" if configured.get(req_key) else "MISSING"
            print(f"  [{status}] .env key: {req_key}")
            if status == "MISSING":
                ok = False
        has_llm = configured.get("GEMINI_API_KEY") or configured.get("GROQ_API_KEY")
        print(
            f"  [{'OK' if has_llm else 'MISSING'}] LLM API keys: "
            f"GEMINI={'set' if configured.get('GEMINI_API_KEY') else 'unset'}, "
            f"GROQ={'set' if configured.get('GROQ_API_KEY') else 'unset'}"
        )
        if not has_llm:
            ok = False
    else:
        print(f"  [FAIL] Missing {env_path}")
        ok = False

    if not DIST_INDEX.is_file():
        print("  [WARN] frontend/dist not built yet (run python run_app.py)")
    elif _is_frontend_stale():
        print("  [WARN] frontend/dist is older than frontend/src (will auto-rebuild on launch)")
    else:
        print("  [OK] frontend/dist is up to date")

    print(f"[check] Result: {'READY' if ok else 'ISSUES FOUND'}")
    return 0 if ok else 1


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & launch the Lease Management App")
    parser.add_argument("--rebuild", action="store_true", help="Force rebuilding frontend/dist before starting")
    parser.add_argument("--skip-build", action="store_true", help="Skip frontend build check")
    parser.add_argument("--check", action="store_true", help="Run pre-demo environment checks and exit")
    args = parser.parse_args()

    if args.check:
        raise SystemExit(run_preflight_check())

    if not args.skip_build:
        ensure_frontend_built(rebuild=args.rebuild)

    host = os.getenv("WS4_WEB_HOST", "127.0.0.1")
    port = os.getenv("WS4_WEB_PORT", "8000")
    print(f"[run_app] Starting Lease Management App at http://{host}:{port}")
    subprocess.run([sys.executable, str(BACKEND_SCRIPT)], cwd=str(ROOT), check=True)


if __name__ == "__main__":
    main()
