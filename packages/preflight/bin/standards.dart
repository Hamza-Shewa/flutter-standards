import 'dart:convert';
import 'dart:io';

import '../lib/src/baseline.dart';
import '../lib/src/change_rules.dart';
import '../lib/src/pr_form.dart';
import '../lib/src/preflight.dart';
import '../lib/src/push_guard.dart';
import '../lib/src/repo.dart';
import '../lib/src/skills.dart';
import '../lib/src/standard.dart';

const _help = '''
tool/preflight.sh [--skip-osv] [--publish-status]
    Run every check and write build/preflight/report.md.
tool/pr.sh [--title "..."] [--allow-failing] [--promote]
    Write the pull request form, check it, then open or update the pull request.
    With --promote it goes into main, and must bring the files of the base.
tool/pr.sh --check <number>
    Check the form of an existing pull request.
tool/standards.sh rules       Print the rules.
tool/standards.sh skills [--install]
    List the skills that a coding agent needs, or install the missing ones.
tool/standards.sh baseline    Record the old issues, or remove the fixed ones.
tool/standards.sh audit       Check only the dependencies, on any branch.
tool/standards.sh hooks       Check commit messages and pushes, in this clone.
tool/standards.sh update      Move to the newest released version.
tool/standards.sh setup [--kind app|ui_package|logic_package] [--base dev]
                        [--languages assets/locale]
    Write or repair the locked files.
''';

Future<void> main(List<String> args) async {
  try {
    exitCode = await _run(args);
  } on StandardsError catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  }
}

Future<int> _run(List<String> args) async {
  final command = args.firstOrNull ?? 'help';
  final options = command == 'check-message'
      ? const <String, String>{}
      : _parseOptions(command, args.skip(1).toList());
  final standard = Standard(
    File.fromUri(Platform.script).parent.parent.parent.parent.path,
  );
  if (command == 'help' || command == '--help') {
    stdout.write(_help);
    return 0;
  }
  if (command == 'rules') {
    stdout.write(File('${standard.root}/RULES.md').readAsStringSync());
    return 0;
  }

  if (command == 'skills') return _skills(options);

  final root = Repo(
    Directory.current.path,
  ).git(['rev-parse', '--show-toplevel']).trim();
  if (command == 'setup') return _setUp(root, options, standard);
  if (command == 'update') return _update(root);

  final text = Repo(root).read('standards.yaml');
  if (text == null) throw StandardsError('standards.yaml is missing.');
  final repo = Repo(root, config: Config.parse(text));
  switch (command) {
    case 'preflight':
      final passed = await Preflight(
        repo,
        standard,
        skipOsv: options.containsKey('skip-osv'),
      ).run();
      if (options.containsKey('publish-status')) _publishStatus(repo);
      return passed ? 0 : 1;
    case 'baseline':
      final baseline = await recordBaseline(repo, Preflight(repo, standard));
      stdout.writeln(
        '$baselinePath: ${baseline.issueCount} old issues, '
        'coverage ${baseline.coverage ?? 'not recorded'}.',
      );
    case 'audit':
      return await Preflight(repo, standard).audit() ? 0 : 1;
    case 'pr':
      final pr = PullRequest(repo, standard);
      if (options['check'] case final number?) {
        await pr.check(number);
      } else {
        await pr.submit(
          title: options['title'],
          allowFailing: options.containsKey('allow-failing'),
          promote: options.containsKey('promote'),
        );
      }
    case 'hooks':
      installHooks(repo).forEach(stdout.writeln);
    case 'check-push':
      final problems = checkPush(
        repo,
        await utf8.decodeStream(stdin),
        allowFailing: Platform.environment[allowFailingVariable] == '1',
      );
      if (problems.isNotEmpty) throw StandardsError(problems.join('\n'));
    case 'check-message':
      final message = File(args[1]).readAsStringSync();
      final merging =
          repo.tryGit(['rev-parse', '--quiet', '--verify', 'MERGE_HEAD']) !=
          null;
      // Git writes the message of a merge.
      final problems = merging && !creditsTool(message)
          ? const <String>[]
          : checkMessage(message);
      if (problems.isNotEmpty) {
        throw StandardsError(
          'Commit message refused:\n- ${problems.join('\n- ')}',
        );
      }
    default:
      throw StandardsError('Unknown command: $command\n\n$_help');
  }
  return 0;
}

const _flags = {
  'install', 'skip-osv', 'publish-status', 'allow-failing', 'promote', //
};
const _allowed = {
  'preflight': {'skip-osv', 'publish-status'},
  'pr': {'title', 'check', 'allow-failing', 'promote'},
  'skills': {'install'},
  'setup': {'kind', 'base', 'languages'},
};

Map<String, String> _parseOptions(String command, List<String> args) {
  final result = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final name = args[i].startsWith('--') ? args[i].substring(2) : null;
    if (name == null || !(_allowed[command] ?? const {}).contains(name)) {
      throw StandardsError('Unknown option: ${args[i]}\n\n$_help');
    }
    if (_flags.contains(name)) {
      result[name] = '';
    } else if (++i < args.length) {
      result[name] = args[i];
    } else {
      throw StandardsError('--$name needs a value.');
    }
  }
  return result;
}

/// Works outside a set-up repository too, so an agent can check before setup.
int _skills(Map<String, String> options) {
  final home = Platform.environment['HOME']!;
  final text = Repo(Directory.current.path).read('standards.yaml');
  final own = text == null ? const <String>[] : Config.parse(text).skills;
  SkillFolders folders() =>
      SkillFolders(home: home, project: Directory.current.path);
  if (options.containsKey('install')) {
    final before = folders();
    for (final skill in requiredSkills.where((s) => !before.has(s.name))) {
      installSkill(skill, '$home/.claude/skills');
      stdout.writeln('Installed ${skill.name} in $home/.claude/skills');
    }
  }
  final report = skillsReport(folders(), own);
  stdout.writeln(report);
  return report.contains('STOP.') ? 1 : 0;
}

Future<int> _setUp(
  String root,
  Map<String, String> options,
  Standard standard,
) async {
  final file = File('$root/standards.yaml');
  if (!file.existsSync()) {
    if (!options.containsKey('kind')) {
      throw StandardsError('Give --kind the first time.\n\n$_help');
    }
    final text = [
      'kind: ${options['kind']}',
      'base: ${options['base'] ?? 'dev'}',
      if (options['languages'] case final folder?) 'languages: $folder',
      '',
    ].join('\n');
    Config.parse(text); // Refuse a bad value before it is written.
    if (options['languages'] case final folder?
        when !Directory('$root/$folder').existsSync()) {
      throw StandardsError('--languages: there is no folder $folder.');
    }
    file.writeAsStringSync(text);
    stdout.writeln('standards.yaml');
  }
  final repo = Repo(root, config: Config.parse(file.readAsStringSync()));
  final written = setUp(
    repo,
    standard,
    flutterVersion: await installedFlutter(root),
  );
  written.forEach(stdout.writeln);
  if (repo.read(baselinePath) == null) {
    stdout.writeln(
      '\nNext: flutter pub get, then tool/standards.sh baseline, then commit.',
    );
  }
  return 0;
}

/// Pins the newest release, then lets that release write its own files.
Future<int> _update(String root) async {
  final tags = Repo(root).git([
    'ls-remote', '--tags', '--sort=-version:refname', //
    repositoryUrl, 'refs/tags/v*',
  ]);
  final sha = newestRelease(tags);
  if (sha == null) throw StandardsError('No released version was found.');
  final pin = File('$root/$pinPath');
  if (pin.readAsStringSync().trim() == sha) {
    stdout.writeln('This is the newest version.');
    return 0;
  }
  pin.writeAsStringSync('$sha\n');
  final process = await Process.start(
    '$root/tool/standards.sh',
    ['setup'],
    workingDirectory: root,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  if (code == 0) {
    stdout.writeln(
      '\nRead CHANGELOG.md for what changed. Then: flutter pub get, '
      'tool/standards.sh baseline, commit, and tool/preflight.sh.',
    );
  }
  return code;
}

/// Marks the commit on GitHub as checked.
void _publishStatus(Repo repo) {
  final sha = repo.git(['rev-parse', 'HEAD']).trim();
  if (!provesCommit(repo.read(reportPath) ?? '', sha)) {
    throw StandardsError('No status published: this run does not prove $sha.');
  }
  final result = Process.runSync('gh', [
    'api', 'repos/{owner}/{repo}/statuses/$sha', //
    '-f', 'state=success', '-f', 'context=local-preflight',
    '-f', 'description=Preflight passed locally',
  ], workingDirectory: repo.root);
  if (result.exitCode != 0) {
    throw StandardsError('No status published: ${result.stderr}');
  }
  stdout.writeln('Published the status local-preflight for $sha.');
}
