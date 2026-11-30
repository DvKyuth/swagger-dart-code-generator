import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  const remoteSwaggerUrl =
      'https://dev-consumer-api.durianx.com/openapi/merged.json';
  const generatedDirPath = 'test/generated';

  test(
    'downloads remote swagger, runs build_runner, and validates with dart analyze',
    () async {
      final response = await http
          .get(Uri.parse(remoteSwaggerUrl))
          .timeout(const Duration(seconds: 30));

      expect(response.statusCode, inInclusiveRange(200, 299));

      final generatedOutputDir = Directory('$generatedDirPath/lib/generated');
      if (generatedOutputDir.existsSync()) {
        generatedOutputDir.deleteSync(recursive: true);
      }

      final swaggersDir = Directory('$generatedDirPath/lib/swaggers')
        ..createSync(recursive: true);
      File('${swaggersDir.path}/merged.json').writeAsStringSync(response.body);

      File('$generatedDirPath/pubspec.yaml').writeAsStringSync('''
name: remote_swagger_consumer
description: Temporary consumer package for validating generated swagger code.
publish_to: none

environment:
  sdk: ">=3.10.0 <4.0.0"

dependencies:
  chopper: ^8.7.1
  collection: ^1.19.1
  http: ^1.6.0
  json_annotation: ^4.12.0

dev_dependencies:
  build_runner: ^2.16.2
  chopper_generator: ^8.7.1
  json_serializable: ^6.15.2
  swagger_dart_code_generator:
    path: ../..
''');

      File('$generatedDirPath/build.yaml').writeAsStringSync('''
targets:
  \$default:
    builders:
      swagger_dart_code_generator:
        options:
          input_folder: "lib/swaggers"
          output_folder: "lib/generated"
''');

      final pubGetResult = await Process.run('dart', [
        'pub',
        'get',
      ], workingDirectory: generatedDirPath);
      expect(
        pubGetResult.exitCode,
        0,
        reason:
            'dart pub get failed:\n${pubGetResult.stdout}\n${pubGetResult.stderr}',
      );

      final buildResult = await Process.run('dart', [
        'run',
        'build_runner',
        'build',
      ], workingDirectory: generatedDirPath);
      expect(
        buildResult.exitCode,
        0,
        reason:
            'build_runner failed:\n${buildResult.stdout}\n${buildResult.stderr}',
      );

      const expectedFiles = [
        '$generatedDirPath/lib/generated/merged.swagger.dart',
        '$generatedDirPath/lib/generated/merged.swagger.chopper.dart',
        '$generatedDirPath/lib/generated/merged.swagger.g.dart',
        '$generatedDirPath/lib/generated/merged.enums.swagger.dart',
        '$generatedDirPath/lib/generated/client_index.dart',
        '$generatedDirPath/lib/generated/client_mapping.dart',
      ];

      for (final filePath in expectedFiles) {
        final file = File(filePath);
        expect(file.existsSync(), isTrue, reason: 'Missing $filePath');
        expect(file.readAsStringSync(), isNotEmpty, reason: 'Empty $filePath');
      }

      final analyzeResult = await Process.run('dart', [
        'analyze',
      ], workingDirectory: generatedDirPath);
      expect(
        analyzeResult.exitCode,
        0,
        reason:
            'dart analyze failed:\n${analyzeResult.stdout}\n${analyzeResult.stderr}',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
