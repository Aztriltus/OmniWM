# ZmniWM

A personal hard fork of OmniWM, a macOS tiling window manager, being cut down to a scrolling-column tiler for one screen at a time. Swift package: app code in `Sources/OmniWM`, tests in `Tests/OmniWMTests`.

## Before you change anything

1. Read `docs/spec.md`: what the product does, feature by feature, and which parts are built, changing or planned.
2. Read `docs/decisions.md`: why, and what was already turned down. Don't re-propose a rejected option without saying what changed. The newest entry on a topic wins.
3. For implementation work, read `docs/engineering.md`: key files, the strip-down order, build and test commands.
4. If the request conflicts with the spec or decisions, say so before editing.

## After you change something

- User-visible behaviour or settings changed → update `docs/spec.md` in the same commit, including the feature's status. Implementation, strip-down progress or release flow → `docs/engineering.md`.
- The owner decided something (including a "no") → add a dated row to `docs/decisions.md`; mark replaced rows **Superseded** and update that topic's "Where it stands" and "Replaced" lines. When it settles an open question, remove the question.
- Fixed a known issue → remove it from the spec in the same commit.
- Never write secrets into docs or git.

## Ground rules

- This is a hard fork. Never merge or cherry-pick from upstream, and never re-enable the updater.
- The product is opinionated. Do not add a setting, a rebindable key or an option unless the owner decided it; pick the behaviour and record why.
- Removed features stay removed. The spec's "Not in the product" list is the reference.
- Delete a feature's tests, settings, shortcuts and docs in the same change as the feature. Each strip-down stage must end with a building app and a passing test run.
- Layout engines may only be mutated inside a sanctioned `WorldStore` scope.
- Widths are stored as shares of the screen, never pixels.
- No workspaces in anything the user can see or reach. The single internal workspace is an implementation detail.

Build:

```bash
make build
```

Test (full suite, serial):

```bash
swift test
```

Lint and format check:

```bash
make verify
```

Install and launch the dev copy:

```bash
make dev-install
```
