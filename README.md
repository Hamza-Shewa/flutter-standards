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

macOS or Linux, Flutter 3.47 or newer, git, and the GitHub command line tool (`gh`) for
`tool/pr.sh`. Goldens are compared on macOS only.

## Set up a repository

1. Update the base branch, with nothing uncommitted, and create a branch:
   `git switch -c build/adopt-standard`.
2. Get the newest release and run its setup inside your repository. If the
   folder `~/flutter-standards` exists already, run
   `git -C ~/flutter-standards fetch --tags` instead of the first line:

   ```bash
   git clone https://github.com/Hamza-Shewa/flutter-standards.git ~/flutter-standards
   git -C ~/flutter-standards checkout "$(git -C ~/flutter-standards tag --list 'v*' --sort=-version:refname | head -1)"
   dart ~/flutter-standards/packages/preflight/bin/standards.dart setup --kind app --base dev --languages assets/locale
   ```

   `--kind` is `app`, `ui_package` or `logic_package`. Leave out `--languages`
   when there are no translation files.

   Setup replaces `analysis_options.yaml`, the pull request template and the
   three scripts in `tool/`. It deletes other `analysis_options.yaml` files and
   templates. Run `git diff`, and move what you still need to `AGENTS.md`,
   outside the marked block.
3. Run `flutter pub get`, then `tool/standards.sh baseline`. It records the
   issues that exist today. If the packages do not install, it notes that the
   issues were not recorded yet. Fix the packages later and run it again: that
   works once.
4. Tag at least one real test file with `regression`. Put these lines at the
   top of the file, above the imports:

   ```dart
   @Tags(['regression'])
   library;
   ```
5. A package without Flutter code needs `flutter_test` in `dev_dependencies`
   too, because the tests run with `flutter test`.
6. A package in a subfolder, such as `packages/cards/`, is checked too. It needs
   `flutter_test` when it has tests. Git has to ignore its `build/` and
   `.dart_tool/`, and its `pubspec.lock` when you do not commit that.
7. Commit, run `tool/preflight.sh`, push, and run `tool/pr.sh`. The first time,
   it writes the form and says what to fill in. Then run it again.

If preflight fails for a reason that was there before, run
`tool/pr.sh --allow-failing`. It pushes the branch and opens a pull request
that says "do not merge" at the top. It refuses a branch that adds a secret.

Everyone who works in the repository runs `tool/standards.sh hooks` once. It
blocks a commit message or a push that breaks the rules, in that clone. It
never replaces a hook that exists: then it prints the lines to add.

## Update a repository

On a new branch from the base branch, such as `build/update-standard`:

```bash
tool/standards.sh update
flutter pub get
tool/standards.sh baseline
```

Read [CHANGELOG.md](CHANGELOG.md) and do what it asks for. Commit, then run
`tool/preflight.sh`, push, and run `tool/pr.sh`. Do not mix in other work.

## Bring dev into main

For a repository whose base branch is `dev`. Nothing else goes into `main` there,
whatever a branch says in its own `standards.yaml`:

```bash
git fetch origin
git switch -c release/dev-to-main --no-track origin/dev
git merge -s ours -m "Join main into dev" origin/main
git diff origin/dev HEAD    # must show nothing
tool/preflight.sh
git push -u origin release/dev-to-main
tool/pr.sh --promote --title "chore: release dev to main"
```

`-s ours` keeps the files of `dev` and drops what only `main` has. Look at
`git diff origin/dev origin/main` first, and move what you still need to `dev`.
`tool/pr.sh` refuses the branch when it has other files than `dev`, or does not
contain `main`. When one of them moves on, make the branch again. Merge with a
merge commit: a squash loses the join, and `main` and `dev` drift apart again.

## Everyday use

| Command | What it does |
|---|---|
| `tool/preflight.sh` | Runs every check and writes `build/preflight/report.md` |
| `tool/pr.sh` | Writes the form, checks it, then opens or updates the pull request |
| `tool/pr.sh --promote` | The same, but brings `dev` into `main`, with the exact files of `dev` |
| `tool/pr.sh --check 12` | Checks the form of pull request 12 |
| `tool/standards.sh rules` | Prints the rules |
| `tool/standards.sh skills` | Lists the skills that a coding agent needs |
| `tool/standards.sh baseline` | Removes fixed issues from the baseline |
| `tool/standards.sh audit` | Checks only the dependencies, on any branch. For a weekly job |

## When a step fails

| Step | What to do |
|---|---|
| Files match the commit | Undo what hides a change from git: the log names the file and the command |
| Locked standard | `tool/standards.sh setup` restores the files. For an ignore comment, add `, because <reason>` |
| Size | Split the pull request, see section 9 of the rules |
| Names, Commit messages | See sections 8 and 10. Before a push, `git commit --amend` or `git rebase` changes a message. Commits that `main` or `dev` has on the server already are skipped; offline, every commit is checked |
| Case-colliding paths | Rename one of the files |
| Secret scan | Remove the secret and replace it at its source: it stays in the git history. When it says "in an earlier commit", rewrite that commit before you push. For a false alarm, the owner adds a line with a reason to `tool/security/secret_scan_allowlist.txt` |
| Translations | Add the key to every language file |
| Flutter version | Install the version in `.flutter-version` |
| Dependencies | Fix `flutter pub get` in a clean clone, in the root and in the folder that the log names. Steps that need the packages do not run until then |
| Generated code | Run `dart run build_runner clean`, then `dart run build_runner build`, in the package of the file, and commit what changed |
| Formatting | Run `dart format` on the files that are listed |
| Analysis | Fix the new issues. On a changed screen, fix the old text and semantic ID issues too |
| Tests | Fix the code or the test. The list of known failures does not take new entries. When the computer or container runs out of memory, set `FLUTTER_TEST_CONCURRENCY=2` |
| Changed lines are tested | Test the lines that are listed |
| Regression tests | Add a test tagged `regression` that fails without the fix |
| Screens and goldens | Add a `testScreen` test, see [packages/ui_test](packages/ui_test) |
| Dependency audit | Update the package. If that is not possible, a named person accepts the risk until a date in `tool/security/accepted_risks.json` |

## Files that the owner fills in

Each of these lets a problem through, so preflight names it at the top of the
report when a pull request changes it.

`tool/security/secret_scan_allowlist.txt`: path, rule and reason, one per line.

```
lib/config.dart  sentry-dsn  # public by design
```

`tool/security/accepted_risks.json`: who accepted a package risk, why, and until
when. `PENDING` is not a name.

```json
{"accepted": [{"id": "GHSA-xxxx-xxxx-xxxx", "reason": "Not reachable, because ...", "approvedBy": "Full name", "reviewBy": "2027-01-31"}]}
```

`tool/preflight/known_failing_tests.txt`: tests that failed before. The list
can only shrink.

```
test/cards/limit_test.dart::refuses an amount above the limit
```

For a package in a subfolder, the path starts at the root of the repository:
`packages/cards/test/limit_test.dart::...`.

A whole file that does not compile is listed as `<file>::loading <file>`. Its
analyzer errors then count as old too. Remove the line when the file compiles
again: preflight fails until you do.

`standards.yaml` can name more skills for coding agents:

```yaml
skills: our-first-skill, our-second-skill
```

## What this cannot do

- A check that runs on a developer's computer can be skipped there, and a
  report can be written by hand. `tool/pr.sh --check` shows whether a form is
  complete and names the right commit. It cannot prove that the report is
  genuine. Only a server check that is required before a merge closes this gap.
- Nothing can force a coding agent to load a skill. The rules tell it to stop
  without them, and the user can see whether it did.
- A lint rule looks at one file and does not guess. The limits of each rule are
  in [RULES.md](RULES.md).

## Change the standard

1. Open a pull request here. Every rule needs a test that passes and one that
   fails, and `RULES.md` says how it is checked and what it cannot see.
2. Keep it general: no names, addresses or data of a company or a product.
3. Add what repositories must do to `CHANGELOG.md`.
4. After the merge, tag the commit: `git tag -a v1.1.0`. Repositories move when
   they run `tool/standards.sh update`.
