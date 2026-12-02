import 'dart:io';

import 'package:build/build.dart';
import 'package:path/path.dart' as p;
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/swagger_dart_code_generator.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('SwaggerDartCodeGenerator Builder', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('swagger_builder_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'buildExtensions uses POSIX paths, skips .responses.swagger.dart, ignores dirs, and sorts deterministically',
      () {
        final inputDir = Directory(p.join(tempDir.path, 'swaggers'))
          ..createSync(recursive: true);
        final outputDir = p.join(tempDir.path, 'generated');

        File(
          p.join(inputDir.path, 'zeta.YAML'),
        ).writeAsStringSync('openapi: 3.0.0');
        File(p.join(inputDir.path, 'alpha.json')).writeAsStringSync('{}');
        File(p.join(inputDir.path, 'beta.swagger')).writeAsStringSync('{}');
        Directory(p.join(inputDir.path, 'nested.json')).createSync();

        final builder = SwaggerDartCodeGenerator(
          BuilderOptions({
            'input_folder': inputDir.path,
            'output_folder': outputDir,
          }),
        );

        final extensions = builder.buildExtensions;
        final keys = extensions.keys.toList();
        expect(keys.length, equals(3));
        expect(keys[0], endsWith('/alpha.json'));
        expect(keys[1], endsWith('/beta.swagger'));
        expect(keys[2], endsWith('/zeta.YAML'));

        for (final outputs in extensions.values) {
          expect(outputs.any((o) => o.contains('\\')), isFalse);
          expect(
            outputs.any((o) => o.endsWith('.responses.swagger.dart')),
            isFalse,
          );
        }

        expect(
          extensions[keys[0]],
          containsAll([
            endsWith('/alpha.swagger.dart'),
            endsWith('/alpha.enums.swagger.dart'),
            endsWith('/alpha.models.swagger.dart'),
            endsWith('/client_index.dart'),
            endsWith('/client_mapping.dart'),
          ]),
        );
      },
    );

    test(
      'buildExtensions deduplicates overlapping input_urls and registers pending URLs on first input',
      () {
        final inputDir = Directory(p.join(tempDir.path, 'swaggers'))
          ..createSync(recursive: true);
        final outputDir = p.join(tempDir.path, 'generated');

        File(p.join(inputDir.path, 'local_api.json')).writeAsStringSync('{}');

        final builder = SwaggerDartCodeGenerator(
          BuilderOptions({
            'input_folder': inputDir.path,
            'output_folder': outputDir,
            'input_urls': [
              {'url': 'https://example.com/local_api.json'},
              {
                'url': 'https://example.com/remote-pets.yaml',
                'file_name': 'remote_pets.yaml',
              },
            ],
          }),
        );

        final extensions = builder.buildExtensions;
        final firstKey = extensions.keys.first;
        expect(firstKey, endsWith('/local_api.json'));
        expect(
          extensions[firstKey],
          contains(endsWith('/remote_pets.swagger.dart')),
        );
        expect(
          extensions[firstKey]!
              .where((o) => o.endsWith('/local_api.swagger.dart'))
              .length,
          equals(1),
        );
      },
    );

    test(
      'GeneratorOptions.fromJson supports spelled aliases, nested YamlMap, and optional input_folder',
      () {
        final yamlConfig =
            loadYaml('''
output_folder: lib/generated
classes_with_nullable_lists:
  - ".*Response"
overridden_models:
  - file_name: api
    import_url: ../custom.dart
    overriden_models:
      - User
''')
                as YamlMap;

        final options = GeneratorOptions.fromJson(yamlConfig.toMap());
        expect(options.inputFolder, equals(''));
        expect(options.outputFolder, equals('lib/generated'));
        expect(options.classesWithNullabeLists, equals(['.*Response']));
        expect(options.overridenModels.length, equals(1));
        expect(options.overridenModels.first.overridenModels, equals(['User']));
      },
    );
  });
}
