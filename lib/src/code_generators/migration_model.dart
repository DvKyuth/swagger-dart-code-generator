import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';

/// Symbol mapping and path metadata passed to [CodebaseMigrator].
class MigrationSymbolMap {
  const MigrationSymbolMap({
    this.modelRenames = const {},
    this.enumRenames = const {},
    this.enumHelperRenames = const {},
    this.genericWrapperTypes = const {},
    this.genericWrapperRefs = const {},
    this.enumValueRenames = const {},
    this.modelFieldRenames = const {},
    this.modelPropertyTypes = const {},
    this.wrapperNullableFields = const {},
    this.clientMethodReturnWrappers = const {},
    this.widenedNullableFields = const {},
    this.targetGeneratedFilePaths = const {},
    this.importUriReplacements = const {},
  });

  final Map<String, String> modelRenames;
  final Map<String, String> enumRenames;
  final Map<String, String> enumHelperRenames;
  final Map<String, String> genericWrapperTypes;
  final Map<String, GenericTypeRef> genericWrapperRefs;
  final Map<String, Map<String, String>> enumValueRenames;
  final Map<String, Map<String, String>> modelFieldRenames;
  final Map<String, Map<String, String>> modelPropertyTypes;
  final Map<String, String> wrapperNullableFields;
  final Map<String, String> clientMethodReturnWrappers;
  final Map<String, Set<String>> widenedNullableFields;
  final Set<String> targetGeneratedFilePaths;
  final Map<String, String> importUriReplacements;

  bool get isEmpty =>
      modelRenames.isEmpty &&
      enumRenames.isEmpty &&
      enumHelperRenames.isEmpty &&
      genericWrapperTypes.isEmpty &&
      enumValueRenames.isEmpty &&
      modelFieldRenames.isEmpty &&
      wrapperNullableFields.isEmpty &&
      widenedNullableFields.isEmpty &&
      importUriReplacements.isEmpty;
}

/// A single source-offset replacement applied to a Dart file.
class MigrationEdit {
  const MigrationEdit({
    required this.offset,
    required this.length,
    required this.replacement,
    required this.oldSymbol,
    required this.newSymbol,
    required this.line,
  });

  final int offset;
  final int length;
  final String replacement;
  final String oldSymbol;
  final String newSymbol;
  final int line;
}

/// Non-fatal warning emitted during codebase migration.
class MigrationWarning {
  const MigrationWarning({
    required this.filePath,
    required this.line,
    required this.message,
  });

  final String filePath;
  final int line;
  final String message;

  @override
  String toString() => '$filePath:$line: $message';
}

/// All edits applied (or planned in dry-run) for a single Dart file.
class MigrationFileChange {
  const MigrationFileChange({required this.filePath, required this.edits});

  final String filePath;
  final List<MigrationEdit> edits;
}

/// Summary and per-file details of an auto-migration run.
class MigrationReport {
  const MigrationReport({
    required this.filesScanned,
    required this.filesModified,
    required this.dryRun,
    required this.changes,
    required this.warnings,
    this.widenedNullableFields = const {},
  });

  static const empty = MigrationReport(
    filesScanned: 0,
    filesModified: 0,
    dryRun: false,
    changes: [],
    warnings: [],
  );

  final int filesScanned;
  final int filesModified;
  final bool dryRun;
  final List<MigrationFileChange> changes;
  final List<MigrationWarning> warnings;
  final Map<String, Set<String>> widenedNullableFields;

  int get totalReplacements =>
      changes.fold(0, (sum, change) => sum + change.edits.length);

  String toSummary() {
    final mode = dryRun ? ' (dry-run)' : '';
    return 'Auto-migration$mode: scanned $filesScanned file(s), '
        '${dryRun ? 'would modify' : 'modified'} $filesModified file(s), '
        '$totalReplacements replacement(s), ${warnings.length} warning(s).';
  }

  String toMarkdown() {
    final buffer = StringBuffer()
      ..writeln('# Swagger Auto-Migration Report')
      ..writeln()
      ..writeln(
        '- **Mode:** ${dryRun ? 'Dry run (no files written)' : 'Applied'}',
      )
      ..writeln('- **Files scanned:** $filesScanned')
      ..writeln(
        '- **Files ${dryRun ? 'to modify' : 'modified'}:** $filesModified',
      )
      ..writeln('- **Total replacements:** $totalReplacements')
      ..writeln('- **Warnings:** ${warnings.length}')
      ..writeln();

    if (widenedNullableFields.isNotEmpty) {
      buffer
        ..writeln('## Widened Nullable Fields on Merged Models')
        ..writeln()
        ..writeln(
          'The following fields became nullable/optional after merging compatible schemas:',
        )
        ..writeln();
      for (final entry in widenedNullableFields.entries) {
        final fields = entry.value.toList()..sort();
        buffer.writeln(
          '- `${entry.key}`: ${fields.map((f) => '`$f`').join(', ')}',
        );
      }
      buffer.writeln();
    }

    if (warnings.isNotEmpty) {
      buffer
        ..writeln('## Warnings')
        ..writeln();
      for (final warning in warnings) {
        buffer.writeln(
          '- `${warning.filePath}:${warning.line}`: ${warning.message}',
        );
      }
      buffer.writeln();
    }

    if (changes.isNotEmpty) {
      buffer
        ..writeln('## Modified Files')
        ..writeln();
      for (final change in changes) {
        buffer.writeln(
          '### `${change.filePath}` (${change.edits.length} replacement(s))',
        );
        for (final edit in change.edits) {
          buffer.writeln(
            '- Line ${edit.line}: `${edit.oldSymbol}` -> `${edit.newSymbol}`',
          );
        }
        buffer.writeln();
      }
    }

    return buffer.toString();
  }
}
