# Repository Maintenance Rules

Follow these conventions whenever making changes in this repository:

## 1. Branding & Copy Standards
- The application name is **Lease Management** (`Lease Management Assistant` / `Lease Management Intelligence`). Never reintroduce `Northstar` branding in UI text, backend prompts, titles, package names, or startup logs.
- Keep all UI labels, headers, and helper text **enterprise-professional** and domain-accurate (e.g., `Active Snowflake Role`, `Governance & Evaluation`, `Quick Demo Cases`). Do not use novelty or playful metaphors in visible copy.

## 2. Rebuild & Single-Command Launch
- Whenever modifying files under `frontend/` (`src/`, `index.html`, configs, or `package.json`), **always rebuild** `frontend/dist/` (`cd frontend && npm run build`) and verify zero TypeScript/Vite errors.
- `run_app.py` automatically detects when any frontend source/config file is newer than `frontend/dist/index.html` and rebuilds before starting the server. Always keep that staleness check intact when updating `run_app.py`.
- Whenever modifying Python scripts (`run_app.py`, `ws4_agents_search/scripts/*.py`), run `python -m py_compile` on touched files.

## 3. Documentation, Changelogs & Screenshots
- After meaningful feature or UI changes, update:
  - `README.md` (and the affected workstream README, e.g., `ws4_agents_search/README.md`)
  - `docs/CHANGELOG.md` with a concise dated entry covering what changed and what was fixed
- **Do NOT automatically capture screenshots after every UI change.** Ask the user before taking fresh screenshots in `docs/images/` (so they can be refreshed once after a batch of changes). When approved, capture fresh screenshots, **delete any outdated screenshots**, and update image references in `README.md`.

## 4. Security & Git Hygiene
- Never print, hardcode, or commit secrets from `.env` files (`ws4_agents_search/.env` is gitignored).
- Never commit `frontend/node_modules/`, `frontend/dist/`, or `__pycache__/`.
- Only commit and push when explicitly asked by the user.
