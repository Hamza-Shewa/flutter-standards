# Rules

These rules apply to every repository that uses this standard.

- **Checked**: preflight or the linter fails when the rule is broken.
- **Review**: a reviewer checks it, because a tool cannot.

Old code is not rewritten to meet a new rule. Issues that existed when a
repository adopted the standard are listed in `tool/standards/baseline.json`.
That list can only shrink.

## 1. Kinds of repository

`standards.yaml` states what the repository is.

| Kind | Unit | Regression | Widget and golden |
|---|---|---|---|
| `app` | Yes | Yes | Yes |
| `ui_package` | Yes | Yes | Yes |
| `logic_package` | Yes | Yes | No |

## 2. Coding style

| Rule | How |
|---|---|
| `analysis_options.yaml` is the generated file, unchanged. There is no second one in a subfolder | Checked |
| No analyzer errors, and no new lint issues. Errors in a test file are old when `known_failing_tests.txt` lists it and it does not load | Checked |
| Changed Dart files are formatted with `dart format` | Checked |
| A new `// ignore:`, `// ignore_for_file:` or `// coverage:ignore-...` gives a reason: `// ignore: rule_name, because ...`. Rules that have a lint name in this document need a prefix: `// ignore: flutter_standards_rules/hardcoded_text, because ...` | Checked |
| A feature keeps the folder layout its repository already uses | Review |
| Comments explain why, not what | Review |

## 3. Design patterns

| Rule | Lint name | How |
|---|---|---|
| UI does not import network, storage or infrastructure code | `ui_imports_infrastructure` | Checked |
| Blocs and cubits do not use `BuildContext` | `context_in_bloc` | Checked |
| A class that extends `Bloc` ends in `Bloc`; one that extends `Cubit` ends in `Cubit` | `bloc_name` | Checked |
| Money is not a `double` | `money_as_double` | Checked |
| Validation and flow decisions live in blocs or use cases, not in widgets | | Review |
| High-level code depends on abstractions; concrete classes are wired in one place | | Review |

What these rules cannot see, so a reviewer has to:

- `ui_imports_infrastructure`: infrastructure that another file exports or
  wraps, and packages that are not on its list.
- `context_in_bloc`: a helper class that holds the context for the bloc.
- `money_as_double`: it judges by names, so `double total` passes. It also
  misses `num`, and a double inside another type.

## 4. Text and languages

| Rule | Lint name | How |
|---|---|---|
| No user-facing text written directly in UI code | `hardcoded_text` | Checked |
| A new translation key exists in every language file | | Checked |
| Screens work right to left | | Checked by goldens |

`hardcoded_text` finds text that goes straight to a widget, or to a function
that has a `BuildContext`. It cannot see text that first goes through a variable
that is not `const`, a model or the state of a bloc.

## 5. Semantic IDs

Automated tests and accessibility tools find a control by its semantic ID.

| Rule | Lint name | How |
|---|---|---|
| Every control a user can tap or type in has one | `semantic_id_missing` | Checked |
| Format is `area.screen.element`: lower case, digits and `_`. A shared widget may leave out the screen | `semantic_id_format` | Checked |
| No line numbers, such as `.l92`: they change on every edit | `semantic_id_format` | Checked |
| No customer data, such as an account, card or phone number | `semantic_id_customer_data` | Checked |
| Unique on the screen | | Checked by `testScreen` |

What these rules cannot see, so a reviewer has to:

- `semantic_id_missing`: one ID around several controls counts for all of them.
- `semantic_id_format`: IDs that a function returns, or that are joined with `+`.
- `semantic_id_customer_data`: it judges by names, so a phone number in a
  variable called `value` passes.

On a new or changed screen, every issue in sections 4 and 5 must be fixed,
including the old ones.

## 6. Tests

| Rule | How |
|---|---|
| At least 80% of the changed lines that can run are covered by tests | Checked |
| Total coverage does not fall below the baseline | Checked |
| A change to `dart_test.yaml` adds only tag names, comments, `timeout` and `concurrency`, because other settings can hide tests | Checked |
| No test fails, except those listed in `tool/preflight/known_failing_tests.txt`. That list can only shrink | Checked |
| A package in a subfolder whose `lib/` changed has tests | Checked |
| At least one test is tagged `regression` | Checked |
| A bug fix (a `fix/` or `hotfix/` branch, or a `fix` commit) adds or changes a test tagged `regression` | Checked |
| The regression test failed before the fix | Review |
| Assertions check behaviour, not only that nothing was thrown | Review |

Tests run with `flutter test` in the root of the repository, so every kind of
repository has `flutter_test` in `dev_dependencies`.

### Packages in subfolders

Every folder with a `pubspec.yaml`, such as `packages/cards/`, is a package of
its own. Preflight installs it, analyzes it, writes its generated code again,
runs its tests and audits its dependencies. Its tests and coverage count
together with those of the root, so it needs `flutter_test` too when it has
tests. The report names the packages that have none.

Two kinds of folders are different:

- The `example/` of a package is installed and analyzed, but its tests do not
  run, because they are often old template code. The report names them. Its
  dependencies are not audited. Tests that matter belong in the package itself.
- A `pubspec.yaml` below a `test/` folder is data of a test.

What preflight does not check in a package in a subfolder, so a reviewer has to:
screens and goldens (the next part) and the names of files (section 8).

### Screens (`app` and `ui_package`)

A new or changed screen needs a `testScreen` test. It covers four states:
loading, data, empty and error. A state that cannot happen needs a written
reason. For each state it compares a golden image in every language, on a
normal and a small phone. It also fails on overflow, on text that is cut off or
that the font cannot draw, on states that look the same, and on duplicate or
badly formed semantic IDs.

A screen is a class whose name ends in `Page` or `Screen` and that extends a
widget. In a `ui_package`, every widget is one.

Taps and other actions need their own widget test. The coverage rule catches
most that are missing. For a control made of parts, such as a code field with
six boxes, tap across its whole width: test tools and screen readers tap the
centre, which can be a gap.

After `flutter test --update-goldens`, open the new images and look at them. A
golden only proves that the screen did not change, not that it is right.

Goldens are compared on macOS only, because text renders differently on other
systems. The report says when they were not compared.

## 7. Safety

| Rule | How |
|---|---|
| What was checked is what is committed: no skipped files, no local package overrides | Checked |
| No secrets, signing files or env files in git, also not in an earlier commit of the branch (`.env.example` is allowed) | Checked |
| No known vulnerable, retracted or discontinued packages, unless a named person accepted the risk until a date | Checked |
| Generated code is up to date. Preflight clears the build cache, deletes the changed ones and lets the generator write them again. What it cannot check that way is listed in the report for the reviewer | Checked |
| The Flutter version is the one in `.flutter-version` | Checked |

## 8. Names

| What | Rule | Example | How |
|---|---|---|---|
| Branch | `<type>/<short-name>`, lower case, hyphens, at most 60 characters | `feature/card-limits` | Checked |
| Branch types | `feature`, `fix`, `hotfix`, `refactor`, `perf`, `test`, `docs`, `build`, `ci`, `chore`, `release` | | Checked |
| File and folder | `snake_case`, for new or renamed Dart files in `lib/` and `test/`. Folders that already exist keep their name | `card_limits/` | Checked |
| Type | `UpperCamelCase`. Members and constants `lowerCamelCase` | `CardLimits`, `maxAmount` | Checked |
| Main type of a file | A new file with a page, screen, dialog, sheet, bloc, cubit, state, event, service, repository, use case or model is named after it. The type may have a shared prefix | `CardLimitsPage` in `card_limits_page.dart` | Checked |
| Boolean | Reads as a yes or no question | `isLocked`, `hasLimit` | Review |
| Test | Says what must happen, not which function runs | `refuses an amount above the limit` | Review |

Do not shorten words, except ones that everybody uses, such as `id` or `url`.

## 9. Size of a pull request

One pull request does one thing: one feature, one fix or one refactor.

`pubspec.yaml` and `pubspec.lock` belong to that one thing. When a change needs a
new package, or a newer version or commit of one, update both files in the same
pull request as the code that needs it, not in a separate one. This also holds
for a package of your own team. Change only the packages that the code needs.
Open a pull request with only these files when no code goes with them, such as a
security update. How: Review.

When the package change is not merged yet, open the pull request as a draft that
points to the commit of the open one. After that merge, move the lock file to the
merged commit in the same pull request, and run preflight again.

| Limit | How |
|---|---|
| At most 600 changed lines outside `test/` | Checked |
| At most 20 changed files outside `test/` | Checked |
| At most 1,200 changed lines of tests | Checked |

The `test/` folder of a package in a subfolder counts as `test/` too.

Added and removed lines both count. These do not count: generated files, lock
files, images and goldens, fonts, the locked files of this standard, the lines
of a deleted file, and a file that only moved.

Split a larger feature into steps that each work and can be merged alone:

1. Models, use cases and their unit tests.
2. The bloc and its tests.
3. Each screen, with its goldens.
4. The route or button that lets users reach it, last. Until then, nobody sees
   unfinished work.

A new app starts with an empty shell, then one pull request for each feature.
Put moves, renames and formatting in a pull request of their own.

When a change cannot be split, such as a framework upgrade, open it with
`tool/pr.sh --allow-failing`. That refuses a branch that adds a secret. The
pull request is marked "do not merge", and the owner of the repository decides.

## 10. Commit messages

```
<type>(<scope>): <what changes>

<why, and anything the reader cannot see in the code>
```

| Rule | How |
|---|---|
| Types: `feat`, `fix`, `refactor`, `perf`, `test`, `docs`, `build`, `ci`, `chore`, `revert` | Checked |
| The scope is optional: one lower-case word for the area | Checked |
| The first line has at most 72 characters, more than one word after the type, and no full stop at the end | Checked |
| The second line is empty | Checked |
| `feat`, `fix`, `refactor`, `perf` and `revert` have a body that says why | Checked |
| Commit under your own name, not that of a tool | Checked |
| Each commit builds and does one thing | Review |

Commits that `main` or `dev` has on the server already are not checked again when
a branch joins one of them into the base branch. The join itself is. When
preflight cannot ask the server, it checks every commit.

Example:

```
fix(transfers): refuse an amount above the daily limit

The server refused it only after the customer had entered the code.
```

## 11. Pull requests

| Rule | How |
|---|---|
| Opened with `tool/pr.sh`, so the form is complete | Checked |
| Goes into the base branch. Where the base is not `main`, only `tool/pr.sh --promote` goes into `main`: it contains `main` and has the exact files of `dev` | Checked |
| The title follows the rules for the first line of a commit message | Checked |
| Every section is filled in, and no answer is used twice. "Not applicable" needs a reason | Checked |
| "For the reviewer" says where to start, what needs care and what is mechanical | Checked that it is filled in |
| Preflight passed on the exact commit | Checked |
| No tool is credited as an author, co-author or helper | Checked for commits and pull requests |

## 12. Coding agents

These rules are for any AI agent that works in the repository, and for every
agent that it starts.

### Required skills

Run `tool/standards.sh skills` before anything else in a session. If a skill is
missing, or the command does not run, stop. Do not plan, edit, run or commit anything. Show the user the
list and let them choose: they install the skills, or they agree that you run
`tool/standards.sh skills --install`. Start only when nothing is missing.
Never install a skill without that agreement. An agent that was started by
another agent reports to it and stops.

Load the matching skill before the work starts, without waiting to be asked.
When a task matches several, load them all.

| When | Skill |
|---|---|
| Writing, fixing, refactoring or reviewing code, or choosing a package | `ponytail` |
| Every chat reply. Never code, comments, commits, pull requests or reports | `caveman` |
| Anything about UI or UX. The design system of the app wins over the skill | `ui-ux-pro-max` |
| A new design or a visual redesign, as well | `frontend-design` |
| Anything about security | `security-audit` |
| Writing tests | `dart-add-unit-test`, `flutter-add-widget-test` or `flutter-add-integration-test`, and `assertion-quality` |
| Reviewing tests | `assertion-quality` and `test-anti-patterns` |
| Whatever `skills` in `standards.yaml` adds | As the skill says |

These rules and the instructions of the repository win over a skill. Do not run
scripts that come with a skill unless the user agrees.

### Work

- Start independent work in parallel, and never let two agents edit one file.
- Tell every agent that you start which of these skills to load.
- When a hook or a check blocks you, fix the cause. Never use `--no-verify`,
  and never change or switch off a check, unless the user approves it for that
  exact commit or push.
- Do not credit an AI tool anywhere: not as an author, a co-author or a helper,
  and not in a branch name.
- Do not merge, force-push or delete a remote branch without approval for that
  exact action.
