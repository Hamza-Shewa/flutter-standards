import 'dart:io';

import 'package:flutter_standards_preflight/src/repo.dart';
import 'package:flutter_standards_preflight/src/skills.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Sandbox home;
  late Sandbox project;
  setUp(() {
    home = Sandbox();
    project = Sandbox();
  });
  SkillFolders folders() =>
      SkillFolders(home: home.root, project: project.root);

  test('finds a skill of the user, the project or a plugin', () {
    home
      ..write('.claude/skills/one/SKILL.md', '')
      ..write('.claude/plugins/cache/market/two/1.0/skills/two/SKILL.md', '')
      ..write('.claude/skills/empty/README.md', '');
    project.write('.agents/skills/three/SKILL.md', '');
    expect(['one', 'two', 'three'].every(folders().has), isTrue);
    expect(folders().has('empty'), isFalse);
  });

  test('says stop, and how to get each skill, while one is missing', () {
    for (final skill in requiredSkills.skip(1)) {
      home.write('.claude/skills/${skill.name}/SKILL.md', '');
    }
    final report = skillsReport(folders(), ['own']);
    final missing = requiredSkills.first;
    expect(report, contains('MISSING ${missing.name}'));
    expect(report, contains('STOP.'));
    expect(report, contains('${missing.source}/tree/${missing.commit}'));
    expect(report, contains('get them from the team: own'));
  });

  test('says nothing about stopping when all are there', () {
    for (final name in [...requiredSkills.map((s) => s.name), 'own']) {
      home.write('.claude/skills/$name/SKILL.md', '');
    }
    final report = skillsReport(folders(), ['own']);
    expect(report, isNot(contains('STOP')));
    expect(report, isNot(contains('MISSING')));
  });

  test('stops when only a skill of the repository itself is missing', () {
    for (final skill in requiredSkills) {
      home.write('.claude/skills/${skill.name}/SKILL.md', '');
    }
    expect(skillsReport(folders(), ['own']), contains('STOP.'));
  });

  test('every source is pinned to a full commit', () {
    for (final skill in requiredSkills) {
      expect(skill.commit, matches(RegExp(r'^[0-9a-f]{40}$')));
    }
  });

  test('installs the pinned version, and never replaces a folder', () {
    final server = Sandbox();
    final source = Directory('${server.root}/owner/name.git')
      ..createSync(recursive: true);
    void git(List<String> args) {
      final r = Process.runSync('git', args, workingDirectory: source.path);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }

    server.write('owner/name.git/skills/one/SKILL.md', 'reviewed');
    git(['init', '-q']);
    git(['config', 'user.email', 'test@example.com']);
    git(['config', 'user.name', 'Test']);
    git(['config', 'uploadpack.allowAnySHA1InWant', 'true']);
    git(['add', '-A']);
    git(['-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'one']);
    final commit = Repo(source.path).git(['rev-parse', 'HEAD']).trim();
    server.write('owner/name.git/skills/one/SKILL.md', 'newer');
    git(['-c', 'core.hooksPath=/dev/null', 'commit', '-qam', 'two']);

    // A local clone needs "<name>.git/.git", which the file protocol finds.
    final skill = Skill('one', 'owner/name', commit, 'skills/one', '');
    final target = '${home.root}/.claude/skills';
    installSkill(skill, target, host: 'file://${server.root}');
    expect(File('$target/one/SKILL.md').readAsStringSync(), 'reviewed');
    expect(
      () => installSkill(skill, target, host: 'file://${server.root}'),
      throwsA(isA<StandardsError>()),
    );
  });
}
