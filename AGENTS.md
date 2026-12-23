# For coding agents

This repository holds one standard for many Flutter repositories. Read
[RULES.md](RULES.md) first. It applies to work here too.

## Set up a repository

Do this only when the user asks for it.

1. Check the required skills (RULES.md, section 12). From a checkout of this
   repository: `dart packages/preflight/bin/standards.dart skills`. Stop unless
   it ends with "All required skills are installed.", and ask the user.
2. Work on a new branch from the base branch, in a clean tree.
3. Follow "Set up a repository" in [README.md](README.md). Find the values:
   - `--kind`: `app` when it has `lib/main.dart`; `ui_package` when it is a
     package with widgets; otherwise `logic_package`.
   - `--base`: the branch that pull requests go to, not always the default one.
   - `--languages`: the folder with `ar.json`, `en.arb` and similar files.
4. Before you replace a file, look at what it had. Rules from an old
   `analysis_options.yaml` or an old form that only this repository needs move
   to its `AGENTS.md`, outside the marked block. Tell the user what you moved
   and what is gone.
5. Tag tests that protect real behaviour with `regression`. Do not write an
   empty test to pass the check.
6. When preflight fails for a reason that was there before, do not hide it.
   Say in the pull request what fails and why.
   `tool/pr.sh --allow-failing` opens it with a warning at the top.

Never approve a security risk, accept a secret or add a known failing test in
the name of the user. List them and ask.

## Update a repository

1. Read [CHANGELOG.md](CHANGELOG.md) from the version in use to the newest.
2. Follow "Update a repository" in the README, on a branch of its own.
3. Do what the changelog asks for. Do not mix in other work.
4. Tell the user which rules are new and how many old issues they found.

## Work on this repository

- `packages/preflight`: setup, checks and the form. No runtime dependencies and
  only relative imports, because it runs without `pub get`.
- `packages/rules_plugin`: the lint rules of our own.
- `packages/ui_test`: the golden and screen test helpers.
- `templates`: the locked files. `{{sha}}` and `{{url}}` are filled in.

Every rule has a test that passes and one that fails. Break the rule once and
see its test fail before you finish. Run `dart analyze`, `dart format` and the
tests in each package.

This repository is public. Never add a name, address, host, key or any other
detail of a company, a product or a private repository.
