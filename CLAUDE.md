# CLAUDE.md: devgar/FlareUI (fork of malkkav/FlareUI)

FlareUI is a UI addon for World of Warcraft: Forever, written in Lua. This is a fork. The upstream author
said no more features will be accepted, so the fork keeps our own changes. Upstream's own `AGENTS.md` and
`CONTRIBUTING.md` still apply to code and tests: read them.

## Branches (rules)

- `main`: exact mirror of upstream. Only `git merge --ff-only upstream/main`. Never commit here.
- `pr/visibility-hooks`: `main` + the extension points (what would be proposed upstream). Rebase it on
  `main`; rewriting is fine here (`git push --force-with-lease`).
- `plus`: `main` + a merge of `pr/visibility-hooks` + the companion addon `FlareUIPlus/` (its own folder, with its own history; see
  below). Update it by **merging** `main` and `pr/*`, never by rebasing: releases are tagged here. Never merge
  `plus` into `pr/*`.
- Do not push to `malkkav/FlareUI`. Do not open issues or PRs upstream unless asked.
- Do not create tags unless asked. The sync workflow creates the `plus-<version>` pre-release tags itself;
  upstream's `release.yml` (fires on any tag), `localization.yml` and `discord-changelog.yml` are disabled in
  this fork's Actions settings (the files stay upstream's).
- Do not touch `CHANGELOG.md` or the version in `FlareUI.toc`.
- `plus` is the repository's default branch: scheduled workflows run from it.

## Syncing with upstream

`.github/workflows/sync-upstream.yml` (on `plus`) does this every day at 05:17 UTC and from the Actions tab:
`tools/sync-upstream.sh` updates the three branches and runs the tests, then the workflow pushes them in one
atomic push, attaches `FlareUI-plus-*.zip`, `FlareUIDev-*.zip` and `FlareUIPlus-*.zip` (`tools/install.ps1
-BuildTo`) to the run and to a pre-release, and closes the issue below. A push to `plus` that changes
`FlareUIPlus/` runs it too, so FlareUIPlus gets a pre-release (`plus-<version>.2`, ...) on its own. If a conflict, a test or the push stops it, nothing is pushed and
an issue "Upstream sync needs a hand" says what to do. Resolve it by hand (rerere is only local), push, and run
the workflow again. A sync that changes `.github/workflows` needs the `SYNC_TOKEN` secret (see the workflow).

By hand (or `bash tools/sync-upstream.sh` in Git Bash, which rebuilds the branches from origin and never pushes):

    git fetch --no-tags upstream
    git checkout main && git merge --ff-only upstream/main && git push origin main
    git checkout pr/visibility-hooks && git rebase main     # run the tests, then push --force-with-lease
    git checkout plus && git merge main && git merge pr/visibility-hooks    # run the tests

`git config rerere.enabled true` is on.

**Keep out of upstream's files where we can**, so a sync only conflicts where upstream changes the same code:
- Our tests live in files of their own (`tools/tests/visibility-hooks.lua` on `pr/visibility-hooks`;
  `unitframes-player-mirror.lua` on `plus`), each starting with a copy of the setup of
  the upstream test it came from. Never add blocks to upstream's test files. If upstream changes a fixture and
  one of ours breaks, fix our copy of the setup.
- `Locales/enUS.lua` stays upstream's, byte for byte: never add our phrases. It only feeds upstream's
  CurseForge upload and isn't packaged; `L["..."]` falls back to the English key, so our phrases still show.
- After a sync, `tools/tests/visibility-fades.lua`, `tools/tests/unitframes-live.lua` and `Locales/enUS.lua`
  must be identical to `main` on both branches (`git diff --stat main -- <file>` prints nothing).

## Tests

Needs a LuaJIT binary on PATH: `mise install` provides it per user from `mise.toml` (no system install), then
run the loop inside `mise exec -- pwsh` or call `mise exec -- luajit`. `mise.toml` only exists on `plus`: on
`pr/visibility-hooks` use `mise exec luajit@2.1.1744318430 -- luajit` (or `mise use -g` it once). Each file in `tools/tests/` prints a PASS
line or exits non-zero:

    Get-ChildItem tools/tests/*.lua | Where-Object Name -ne 'perf-helpers.lua' |
        ForEach-Object { luajit $_.FullName; if ($LASTEXITCODE) { "FAILED: $($_.Name)" } }

On `plus`, FlareUIPlus's tests run from its folder too (the sync script runs them):

    Push-Location FlareUIPlus; Get-ChildItem tests/*.lua |
        ForEach-Object { luajit $_.FullName; if ($LASTEXITCODE) { "FAILED: $($_.Name)" } }; Pop-Location

All of them must pass on `pr/visibility-hooks` and on `plus` before anything is pushed.

## FlareUIPlus (companion addon, `plus` only)

`FlareUIPlus/` is a separate addon (`AddOns\FlareUIPlus`: range bar, mana only, Mirror Bars on the
Player frame) that uses FlareUI's
public API (`API.md`). It was added with `git subtree add`, so its history is in `plus`; the old local clone
is only an archive now. It never goes to `main` or `pr/*`, and the FlareUI and FlareUIDev builds leave it out.
Its version is in `FlareUIPlus/FlareUIPlus.toc` (ours, change it when releasing it). Its rules: no taint (never
assign a game global such as `SlashCmdList`), respect secret values and combat restrictions, tests in
`FlareUIPlus/tests/`. `Modules/PlayerMirror.lua` uses FlareUI internals (the `FlareUI` global), so its test,
`tools/tests/unitframes-player-mirror.lua`, runs it against the real `Modules/UnitFrames.lua`.

## A test copy that lives next to the original

`build-flareui-dev.sh` (bash) builds `dist/FlareUIDev.zip`: it renames the folder and TOC, rewrites the
`Interface\AddOns\FlareUI\...` paths, renames the saved variables (`FlareUI2_DB` -> `FlareUIDev2_DB`,
`FlareUI_DB` -> `FlareUIDev_DB`), drops the Curse and Wago project IDs and titles it "FlareUI Dev". Only one of
the two may be enabled in game at a time (the globals are the same).

**Never overwrite or delete the user's original `AddOns\FlareUI` folder**: it is managed by the CurseForge app.

## Task: `tools/install.ps1` (PowerShell, tested on this machine)

Installs from this clone into the game's AddOns folder:

1. Find the Forever AddOns folder. Try the usual places under the Battle.net install
   (`...\World of Warcraft\_forever_\Interface\AddOns`, `_classic_beta_`, `forever`); otherwise ask once and
   keep the answer in an untracked local file. `-AddOnsPath` overrides everything.
2. Build the `FlareUIDev` copy from the working tree with the same rules as `build-flareui-dev.sh` (a
   PowerShell port) and mirror it into `AddOns\FlareUIDev` (`robocopy /MIR`). It copies and transforms, so it
   cannot be a junction. Never touch `AddOns\FlareUI`.
3. Do the same for `FlareUIPlus` from `FlareUIPlus/` in this clone (or `-PlusPath`): without `tests`, `dist`,
   `build.sh` and dotfiles.
4. Support `-DryRun`. Be idempotent. Say what it did. Warn if it can tell that the game is running.
5. Verify the result: the TOC exists, no `AddOns\FlareUI\` path is left in the `FlareUIDev` copy, and every
   Lua file in it parses (`luajit -bl`).

## Reporting

Work on a branch, commit with clear messages and say what was and was not tested (in game or only the Lua
tests). The assistant on claude.ai reads this repo through the GitHub connector.
