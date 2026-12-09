## What does this change?

<!-- A short description. Link the issue it addresses, e.g. "Fixes #123". -->

## Type of change

- [ ] Bug fix
- [ ] New feature
- [ ] Drive compatibility (new device / bridge support)
- [ ] Documentation
- [ ] Refactor / build / CI

## How was it tested?

- macOS version:
- Mac model (Apple Silicon / Intel):
- Drives and connections tested:

## Checklist

- [ ] `swift build` and `swift test` pass
- [ ] Tests added or updated for logic changes
- [ ] No writes outside TrueDrive's own temporary test files; raw device access stays read-only
- [ ] No network access, telemetry or new runtime dependencies added
- [ ] No personal data (serials, user names, local paths) in code, fixtures, logs or screenshots
- [ ] CHANGELOG.md updated under **Unreleased** (for user-visible changes)
