# Flutter standards

One standard for many Flutter repositories: the same lint rules in every IDE,
the same checks before a merge, and the same pull request form.

- **[RULES.md](RULES.md)**: what the rules are, and which ones a tool checks.
- **[AGENTS.md](AGENTS.md)**: steps for a coding agent that sets up or updates a
  repository.
- **[CHANGELOG.md](CHANGELOG.md)**: what each version changes.

## What a repository gets

| File | Purpose | Locked |
|---|---|---|
| `.standards-version` | The commit of this repository that is in use | Yes |
| `analysis_options.yaml` | Every lint rule and the format settings | Yes |
| `tool/standards.sh`, `tool/preflight.sh`, `tool/pr.sh` | Start the tools at that commit | Yes |
| `.github/pull_request_template.md` | The form | Yes |
| `AGENTS.md` | A marked block with the rules for coding agents. The rest is yours | The block |
| `standards.yaml` | The kind of repository, its base branch, translations and extra skills | No |
| `tool/standards/baseline.json` | Issues from before. The list can only shrink | Only shrinks |

A locked file must match this repository byte for byte. Preflight fails when
one differs. To change a rule, change it here and release a new version.

## Requirements

Flutter 3.47 or newer, git, and the GitHub command line tool (`gh`) for
`tool/pr.sh`. Goldens are compared on macOS only.

## Set up a repository

1. Start from the base branch, with nothing uncommitted.
2. Get the newest release and run its setup inside your repository:

   ```bash
   git clone https://github.com/Hamza-Shewa/flutter-standards.git ~/flutter-standards
   git -C ~/flutter-standards checkout "$(git -C ~/flutter-standards tag --list 'v*' --sort=-version:refname | head -1)"
   dart ~/flutter-standards/packages/preflight/bin/standards.dart setup --kind app --base dev --languages assets/locale
   ```

   `--kind` is `app`, `ui_package` or `logic_package`. Leave out `--languages`
   when there are no translation files.
3. Run `flutter pub get`, then `tool/standards.sh baseline`. It records the
   issues that exist today.
4. Tag at least one real test with `regression`: `@Tags(['regression'])`.
5. Commit, run `tool/preflight.sh`, push, and open the pull request with
   `tool/pr.sh`.

Everyone who works in the repository runs `tool/standards.sh hooks` once. It
blocks a commit message or a push that breaks the rules, in that clone.

## Update a repository

```bash
tool/standards.sh update
flutter pub get
tool/standards.sh baseline
tool/preflight.sh
```

Read the changelog, commit, and open a pull request for the update alone.

## Everyday use

| Command | What it does |
|---|---|
| `tool/preflight.sh` | Runs every check and writes `build/preflight/report.md` |
| `tool/pr.sh` | Writes the form, checks it, then opens or updates the pull request |
| `tool/pr.sh --check 12` | Checks the form of pull request 12 |
| `tool/standards.sh rules` | Prints the rules |
| `tool/standards.sh skills` | Lists the skills that a coding agent needs |
| `tool/standards.sh baseline` | Removes fixed issues from the baseline |

## When a step fails

| Step | What to do |
|---|---|
| Locked standard | `tool/standards.sh setup` restores the files. For an ignore comment, add `, because <reason>` |
| Size | Split the pull request, see section 9 of the rules |
| Names, Commit messages | See sections 8 and 10. Before a push, `git commit --amend` or `git rebase` changes a message |
| Case-colliding paths | Rename one of the files |
| Secret scan | Remove the secret and replace it at its source: it stays in the git history. For a false alarm, the owner adds a line with a reason to `tool/security/secret_scan_allowlist.txt` |
| Translations | Add the key to every language file |
| Flutter version | Install the version in `.flutter-version` |
| Dependencies | Fix `flutter pub get` in a clean clone. Steps that need the packages do not run until then |
| Generated code | Commit what `dart run build_runner build` changed |
| Formatting | Run `dart format` on the files that are listed |
| Analysis | Fix the new issues. On a changed screen, fix the old text and semantic ID issues too |
| Tests | Fix the code or the test. The list of known failures does not take new entries |
| Changed lines are tested | Test the lines that are listed |
| Regression tests | Add a test tagged `regression` that fails without the fix |
| Screens and goldens | Add a `testScreen` test, see [packages/ui_test](packages/ui_test) |
| Dependency audit | Update the package. If that is not possible, a named person accepts the risk until a date in `tool/security/accepted_risks.json` |

## What this cannot do

A check that runs on a developer's computer can be skipped there. The report
names the commit that it ran on, and `tool/pr.sh --check` shows whether a pull
request has a valid one, so reviewers can see it. Only a server check that is
required before a merge closes this gap.

## Change the standard

1. Open a pull request here. Every rule needs a test that passes and one that
   fails, and `RULES.md` says how it is checked.
2. Keep it general: no names, addresses or data of a company or a product.
3. Add what repositories must do to `CHANGELOG.md`.
4. After the merge, tag the commit: `git tag -a v1.1.0`. Repositories move when
   they run `tool/standards.sh update`.
