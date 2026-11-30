import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_enums_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_enums_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

GeneratorOptions _options({bool enumsCaseSensitive = true}) => GeneratorOptions(
  inputFolder: 'lib/swaggers',
  outputFolder: 'lib/generated',
  enumsCaseSensitive: enumsCaseSensitive,
);

void main() {
  group('SwaggerEnumsGeneratorV3', () {
    test(
      'generates string and integer enums without unused collection import',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Status': {
                'type': 'string',
                'enum': ['active', 'inactive'],
              },
              'Priority': {
                'type': 'integer',
                'enum': [1, 2, 3],
              },
            },
          },
        });

        final generator = SwaggerEnumsGeneratorV3(_options());
        final allEnums = generator.generateAllEnums(
          fileName: 'api',
          root: root,
        );
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(
          output,
          isNot(contains("import 'package:collection/collection.dart';")),
        );
        expect(output, contains('enum Status'));
        expect(output, contains('swaggerGeneratedUnknown(null)'));
        expect(output, contains("@JsonValue('active')"));
        expect(output, contains('enum Priority'));
        expect(output, contains('@JsonValue(1)'));
      },
    );
  });

  group('SwaggerEnumsGeneratorV2', () {
    test('generates V2 enums from definitions', () {
      final root = SwaggerRoot.fromJson({
        'swagger': '2.0',
        'definitions': {
          'Color': {
            'type': 'string',
            'enum': ['red', 'green', 'blue'],
          },
        },
      });

      final generator = SwaggerEnumsGeneratorV2(_options());
      final allEnums = generator.generateAllEnums(fileName: 'api', root: root);
      final output = generator.generate(
        root: root,
        fileName: 'api',
        allEnums: allEnums,
      );

      expect(output, contains('enum Color'));
      expect(output, contains("@JsonValue('red')"));
    });
  });
}
