# Repository instructions (`true-hrv-watch`)

## Local Python checks (CI parity)

Run the same Ruff checks enforced by `.github/workflows/ci.yml` before opening a pull request:

```bash
# Strict cloud-parity lint and formatting on tests and scripts
ruff check tests scripts
ruff format --check tests scripts

# Bug-only lint (F, B, E9) on exploratory research scripts
ruff check --select F,B,E9 research
```

## Cutting releases

Follow SemVer (`vMAJOR.MINOR.PATCH`) on `main` for every Connect IQ Store release:

- **Patch (`vX.Y.Z+1`)**: bug fixes, layout tweaks, or device-compatibility fixes.
- **Minor (`vX.Y+1.0`)**: new metrics, screens, sync features, or settings.
- **Major (`vX+1.0.0`)**: breaking protocol/data changes or major engine/UX overhauls.
- **Skip a release** for docs-only updates or internal CI/test chores that do not ship a new `.iq` package.

### Release checklist
1. Ensure `main` passes all project verification and unit tests.
2. Update version metadata and store notes/changelog (`store/`, `docs/`) before tagging.
3. Build and validate the `.iq` export for Connect IQ Store submission.
4. Cut the GitHub release targeting `main`:
   ```bash
   gh release create vX.Y.Z \
     --repo jramosg/true-hrv-watch \
     --target main \
     --title "TrueHRV X.Y.Z — <short summary>" \
     --notes "<concise bulleted changelog>"
   ```
