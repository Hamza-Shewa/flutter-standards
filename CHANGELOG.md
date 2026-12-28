# Changelog

Each version says what a repository must do to move to it.

## v1.0.8

To move to it: `tool/standards.sh update`.

- `pubspec.yaml` and `pubspec.lock` change in the same pull request as the code
  that needs them. A pull request with only these files is for a change without
  code, such as a security update. The size limits have never counted lock files.
  No check changed. See "Size of a pull request" in the rules.

## v1.0.7

To move to it: `tool/standards.sh update`.

- "Commit messages" also skips commits that `dev` has on the server already, so
  that a branch can join `dev` into another base branch. New commits and the join
  itself are still checked. Without `dev` on the server, offline, or with `dev`
  as the base, nothing changes.

## v1.0.6

To move to it: `tool/standards.sh update`.

- `tool/pr.sh --promote` opens a pull request that brings `dev` into `main`. It
  accepts only a branch that contains `main` and has the exact files of `dev`,
  whatever the branch says in its own `standards.yaml`. `--check` asks for the
  same. See "Bring dev into main" in the README.
- When the `dev` of the server has another base than `main`, a branch that sets
  `base: main` cannot go into `main` either.
- "Commit messages" skips commits that `main` has on the server already, so that
  a branch can join `main` into the base branch. New commits and the join itself
  are still checked. Without `main` on the server, offline, or with `main` as
  the base, every commit is checked as before.

## v1.0.5

To move to it: `tool/standards.sh update`. The lint list has two more rules, so
record the baseline again.

- New lints: `prefer_iterable_whereType` and
  `prefer_for_elements_to_map_fromIterable`. They are part of `flutter_lints`
  and were left out by mistake.

## v1.0.4

To move to it: `tool/standards.sh update`.

- "Generated code" starts from an empty build cache. The cache could hide an
  outdated file that a checkout or a merge put back. The step takes about half a
  minute longer.
- `FLUTTER_TEST_CONCURRENCY` limits how many tests run at once.

## v1.0.3

To move to it: `tool/standards.sh update`. The lint list has one more rule, so
record the baseline again.

- Analyzer errors in a listed test file pass only when the test run shows that
  the file does not load. v1.0.2 let them pass in any listed file.
- A listed file that loads again must leave `known_failing_tests.txt`.
- `tool/standards.sh audit` checks only the dependencies, on any branch. Use it
  in a weekly job.
- The audit ends with an error when a service stops halfway, is silent, or
  answers something unexpected. An accepted risk needs a reason.
- New lint: `unnecessary_statements`.
- The form asks for new packages, new secrets and changed code owners.

## v1.0.2

To move to it: `tool/standards.sh update`.

- The dependency audit asks pub.dev about the installed versions only. It no
  longer fails when the branch of a git package has moved on. Security
  advisories come from osv.dev alone, which has those of pub.dev too.
- Analyzer errors in a test file count as old when the file is listed in
  `known_failing_tests.txt` because it does not load. The list still cannot
  grow without the owner's approval.

## v1.0.1

Closes four gaps in the checks. To move to it: `tool/standards.sh update`.

- `tool/pr.sh --allow-failing` refuses a branch that adds a secret.
- The secret scan reads every commit of the branch, not only the last one.
- A changed `dart_test.yaml` may contain only tag names, comments, `timeout`
  and `concurrency`.
- An env file with random numbers must match the generated one in all else.
- A file with a generated name needs the header of a generator, in every
  folder.
- The report lists every changed generated file that is new or that the
  generator did not write again in this run.

## v1.0.0

First version. To adopt it, follow "Set up a repository" in README.md.
