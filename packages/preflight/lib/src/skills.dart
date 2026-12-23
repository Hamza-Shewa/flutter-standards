import 'dart:io';

import 'repo.dart';

/// A skill that a coding agent must have before it starts.
class Skill {
  const Skill(this.name, this.source, this.commit, this.path, this.when);

  final String name;

  /// `owner/name` on GitHub.
  final String source;

  /// The version that was reviewed. Skills are instructions that an agent
  /// follows, so a newer one is read first and then pinned here.
  final String commit;
  final String path;
  final String when;
}

const requiredSkills = [
  Skill(
    'ponytail',
    'DietrichGebert/ponytail',
    'c01848810e995f356b91dfcf5d1d24fa8c5dda67',
    'skills/ponytail',
    'Writing, fixing, refactoring or reviewing code, or choosing a package',
  ),
  Skill(
    'caveman',
    'JuliusBrussee/caveman',
    '95227c7c981aa64e97c2398cb3d704e2612fe4b7',
    'skills/caveman',
    'Every chat reply. Never in code, comments, commits or pull requests',
  ),
  Skill(
    'ui-ux-pro-max',
    'nextlevelbuilder/ui-ux-pro-max-skill',
    'a38d04c3d5c298c851dbe5e6ee1965ee3de42cb5',
    '.claude/skills/ui-ux-pro-max',
    'Anything about UI or UX: designing, building, reviewing or fixing it',
  ),
  Skill(
    'frontend-design',
    'anthropics/claude-plugins-official',
    'c9308d8f85c0dd11919e9c9620743e5246980241',
    'plugins/frontend-design/skills/frontend-design',
    'A new design or a visual redesign, together with ui-ux-pro-max',
  ),
  Skill(
    'security-audit',
    'cloudflare/security-audit-skill',
    'c1c8a8c1471069fb0e188eeaff69b8e8db6564a8',
    'skills/security-audit',
    'Anything about security: questions, reviews and audits',
  ),
  Skill(
    'dart-add-unit-test',
    'flutter/skills',
    'fbb6bbcc0dd77ee4e0bb55738cfe47528c908aab',
    'skills/dart-add-unit-test',
    'Writing unit tests',
  ),
  Skill(
    'flutter-add-widget-test',
    'flutter/skills',
    'f289b7791b1ea68296f236109ea32996ea32f847',
    'skills/flutter-add-widget-test',
    'Writing widget and golden tests',
  ),
  Skill(
    'flutter-add-integration-test',
    'flutter/skills',
    '353d814f21dafcf24852071fa111ed21ab167522',
    'skills/flutter-add-integration-test',
    'Writing integration tests',
  ),
  Skill(
    'assertion-quality',
    'dotnet/skills',
    '8bbf2bfd61d7a99abbdc2758b22f47e03378b875',
    'plugins/dotnet-test/skills/assertion-quality',
    'Writing or reviewing tests',
  ),
  Skill(
    'test-anti-patterns',
    'dotnet/skills',
    '691cd472a108927024b575e4599d273bca62c60c',
    'plugins/dotnet-test/skills/test-anti-patterns',
    'Reviewing tests',
  ),
];

/// Finds skills in the folders that coding agents read.
class SkillFolders {
  SkillFolders({required String home, required String project})
    : _folders = [
        for (final root in [home, project])
          for (final agent in ['.claude', '.agents', '.codex'])
            '$root/$agent/skills',
      ],
      _plugins = '$home/.claude/plugins/cache';

  final List<String> _folders;
  final String _plugins;

  /// Skills inside installed plugins: `<market>/<plugin>/<version>/skills/`.
  late final Set<String> _fromPlugins = () {
    List<Directory> below(Directory dir) => dir.existsSync()
        ? dir.listSync().whereType<Directory>().toList()
        : const [];
    return {
      for (final market in below(Directory(_plugins)))
        for (final plugin in below(market))
          for (final version in below(plugin))
            for (final skill in below(Directory('${version.path}/skills')))
              if (File('${skill.path}/SKILL.md').existsSync())
                skill.path.split('/').last,
    };
  }();

  bool has(String name) =>
      _fromPlugins.contains(name) ||
      _folders.any((f) => File('$f/$name/SKILL.md').existsSync());
}

/// Copies a skill at its pinned commit into [folder]. It runs nothing from it.
void installSkill(
  Skill skill,
  String folder, {
  String host = 'https://github.com',
}) {
  final target = Directory('$folder/${skill.name}');
  if (target.existsSync()) {
    throw StandardsError('${target.path} exists already. Look at it first.');
  }
  final temp = Directory.systemTemp.createTempSync('skill_');
  try {
    final git = Repo(temp.path)..git(['init', '--quiet']);
    // Leaves out file contents, so checkout gets only the files of the skill.
    git
      ..git(['remote', 'add', 'origin', '$host/${skill.source}.git'])
      ..git([
        'fetch', '--quiet', '--depth=1', '--filter=blob:none', //
        'origin', skill.commit,
      ])
      ..git(['checkout', '--quiet', 'FETCH_HEAD', '--', skill.path]);
    final from = '${temp.path}/${skill.path}';
    if (!File('$from/SKILL.md').existsSync()) {
      throw StandardsError('${skill.source} has no ${skill.path}/SKILL.md.');
    }
    Directory(folder).createSync(recursive: true);
    // cp keeps links as links, so a skill cannot pull in files from outside.
    final copy = Process.runSync('cp', ['-RP', from, target.path]);
    if (copy.exitCode != 0) throw StandardsError('${copy.stderr}');
  } finally {
    temp.deleteSync(recursive: true);
  }
}

/// What an agent reads before it does anything else.
String skillsReport(SkillFolders folders, List<String> ownSkills) {
  final missing = requiredSkills.where((s) => !folders.has(s.name)).toList();
  final missingOwn = ownSkills.where((s) => !folders.has(s)).toList();
  final lines = <String>[
    for (final s in requiredSkills)
      '${folders.has(s.name) ? 'ok     ' : 'MISSING'} ${s.name}: ${s.when}',
    for (final name in ownSkills)
      '${folders.has(name) ? 'ok     ' : 'MISSING'} $name: required by this repository',
  ];
  if (missing.isEmpty && missingOwn.isEmpty) {
    return [...lines, '', 'All required skills are installed.'].join('\n');
  }
  return [
    ...lines,
    '',
    'STOP. Do not start the task: required skills are missing.',
    'Show this list to the user and ask them to choose:',
    '  1. they install the skills themselves, or',
    '  2. they agree that you run: tool/standards.sh skills --install',
    'Wait for the answer. Without it, change nothing.',
    if (missing.isNotEmpty) ...[
      '',
      'Sources, at the version that was reviewed:',
      for (final s in missing)
        '  ${s.name}: https://github.com/${s.source}/tree/${s.commit}/${s.path}',
    ],
    if (missingOwn.isNotEmpty) ...[
      '',
      'Not public, get them from the team: ${missingOwn.join(', ')}',
    ],
  ].join('\n');
}
