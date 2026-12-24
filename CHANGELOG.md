# Changelog

Each version says what a repository must do to move to it.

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
