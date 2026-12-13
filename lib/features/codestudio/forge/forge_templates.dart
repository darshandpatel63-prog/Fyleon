import 'dart:io';

import 'package:path/path.dart' as p;

import 'forge_model.dart';

/// Ready-made Forge workflows. Every template is validated by a test. Only the chosen one is written, and the folders are
/// created only when a template is saved.
class ForgeTemplate {
  const ForgeTemplate(this.fileName, this.title, this.description, this.text);

  final String fileName;
  final String title;
  final String description;
  final String text;
}

const forgeTemplates = <ForgeTemplate>[
  ForgeTemplate('project-checks.forge.yml', 'Project checks', 'Finds broken JSON files and writes a SHA-256 list of the project.', '''
schema: fyleon.forge/v1
name: Project checks
description: Find broken JSON files, then write a checksum list of the project.
on: { manual: true }
permissions: { workspace: read-write }
resources: { timeout_minutes: 10 }
jobs:
  checks:
    name: Checks
    steps:
      - name: Check JSON files
        uses: fyleon/validate-json@v1
      - name: Checksums
        uses: fyleon/checksum@v1
        with:
          output: .fyleon/forge/artifacts/SHA256SUMS.txt
'''),
  ForgeTemplate('project-backup.forge.yml', 'Project backup (local)', 'Makes a dated ZIP backup inside the project and checks it.', '''
schema: fyleon.forge/v1
name: Project backup
description: Dated ZIP backup of this project, then a check that the ZIP can be read.
on: { manual: true }
permissions: { workspace: read-write }
inputs:
  name:
    type: string
    default: backup
    description: Start of the backup file name
jobs:
  backup:
    name: Backup
    steps:
      - id: zip
        name: Create the backup
        uses: fyleon/backup-local@v1
        with:
          name: \${{ inputs.name }}
      - name: Check the backup
        uses: fyleon/zip-validate@v1
        with:
          path: \${{ steps.zip.outputs.path }}
'''),
  ForgeTemplate('archive-validation.forge.yml', 'Check a ZIP file', 'Checks that a ZIP inside the project can be read completely.', '''
schema: fyleon.forge/v1
name: Archive validation
description: Check that a ZIP file is complete and has safe entry names.
on: { manual: true }
permissions: { workspace: read }
inputs:
  zip:
    type: string
    required: true
    description: Path of the ZIP inside the project
jobs:
  validate:
    name: Validate
    steps:
      - name: Validate the ZIP
        uses: fyleon/zip-validate@v1
        with:
          path: \${{ inputs.zip }}
'''),
  ForgeTemplate('package-project.forge.yml', 'Package the project', 'Checks JSON, packs the project into build/<name>-<version>.zip and writes its checksum.', '''
schema: fyleon.forge/v1
name: Package project
description: Check JSON files, pack the project into a ZIP and write its checksum.
on: { manual: true }
permissions: { workspace: read-write }
inputs:
  version:
    type: string
    default: 0.1.0
    description: Version used in the file name
jobs:
  check:
    name: Check
    steps:
      - name: Check JSON files
        uses: fyleon/validate-json@v1
  package:
    name: Package
    needs: [check]
    steps:
      - name: Make the ZIP
        uses: fyleon/zip-create@v1
        with:
          output: build/app-\${{ inputs.version }}.zip
          overwrite: "true"
      - name: Checksum
        uses: fyleon/checksum@v1
        with:
          path: build/app-\${{ inputs.version }}.zip
          output: build/app-\${{ inputs.version }}.sha256
'''),
  ForgeTemplate('android-build.forge.yml', 'Android build (desktop only)', 'Runs flutter build on a desktop computer that has Flutter. On Android use GitHub Actions instead.', '''
schema: fyleon.forge/v1
name: Android build
description: Build a debug APK with Flutter. Needs a desktop computer with Flutter installed.
on: { manual: true }
permissions: { workspace: read-write }
resources: { timeout_minutes: 60 }
jobs:
  build:
    name: Build
    steps:
      - name: flutter pub get
        run: flutter pub get
      - name: flutter test
        run: flutter test
        continue-on-error: true
      - name: Build debug APK
        run: flutter build apk --debug
'''),
];

/// Saves a template as `.fyleon/forge/workflows/<fileName>`. Never overwrites: a second copy gets "-2" in its name.
Future<String> saveForgeTemplate(String workspace, ForgeTemplate t) async {
  final dir = Directory(p.join(workspace, forgeWorkflowDir));
  await dir.create(recursive: true);
  var name = t.fileName;
  var i = 2;
  while (File(p.join(dir.path, name)).existsSync()) {
    name = t.fileName.replaceFirst('.forge.yml', '-$i.forge.yml');
    i++;
  }
  final path = p.join(dir.path, name);
  await File(path).writeAsString(t.text.trimLeft());
  return path;
}

/// All workflow files of a project (empty when the folder does not exist).
List<File> listForgeWorkflows(String workspace) {
  final dir = Directory(p.join(workspace, forgeWorkflowDir));
  if (!dir.existsSync()) return const [];
  final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.forge.yml') || f.path.endsWith('.forge.yaml')).toList();
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}
