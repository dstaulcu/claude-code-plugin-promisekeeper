## What and why

<!-- What this changes for a user, and why. -->

## Checklist

- [ ] `plugin.json` `version` bumped, and a `CHANGELOG.md` entry added (if users should receive this)
- [ ] CHANGELOG entry starts with one plain-language line
- [ ] Docs updated in the same change: README command table, `docs/settings.md`, `docs/promises.md`, and the skill's own text
- [ ] README layers and the diagrams in `docs/how-it-works.md` still match the behavior (users, then administrators, then developers)
- [ ] If users must do something after updating: a row in `docs/upgrading.md`
- [ ] Tests pass: `tests\Test-Promises.ps1`, `tests\Test-Hooks.ps1` and `scripts\validate.ps1`
- [ ] Scripts stay Windows PowerShell 5.1 and ASCII-only; every hook error path exits 0
- [ ] Nothing personal (vault paths, names, hosts) in the repo
