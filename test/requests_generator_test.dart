import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_enums_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

void main() {
  group('SwaggerRequestsGenerator', () {
    final options = GeneratorOptions(
      inputFolder: 'lib/swaggers',
      outputFolder: 'lib/generated',
    );

    test('preserves Iterable<String>? for List<T> Header parameters', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'paths': {
          '/items': {
            'get': {
              'operationId': 'getItems',
              'parameters': [
                {
                  'name': 'X-Tags',
                  'in': 'header',
                  'schema': {
                    'type': 'array',
                    'items': {'type': 'string'},
                  },
                },
                {
                  'name': 'X-Token',
                  'in': 'header',
                  'schema': {'type': 'string'},
                },
              ],
              'responses': {
                '200': {'description': 'OK'},
              },
            },
          },
        },
      });

      final generator = SwaggerRequestsGenerator(options);
      final output = generator.generate(
        swaggerRoot: root,
        className: 'ApiClient',
        fileName: 'api',
        allEnums: [],
      );

      expect(output, contains('Iterable<String>? xTags'));
      expect(output, contains('String? xToken'));
    });

    test(
      'handles List<enums.X> query parameters without truncating enum name',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Role': {
                'type': 'string',
                'enum': ['admin', 'user'],
              },
            },
          },
          'paths': {
            '/users': {
              'get': {
                'operationId': 'getUsers',
                'parameters': [
                  {
                    'name': 'roles',
                    'in': 'query',
                    'required': false,
                    'schema': {
                      'type': 'array',
                      'items': {'\$ref': '#/components/schemas/Role'},
                    },
                  },
                ],
                'responses': {
                  '200': {'description': 'OK'},
                },
              },
            },
          },
        });

        final enumsGenerator = SwaggerEnumsGeneratorV3(options);
        final allEnums = enumsGenerator.generateAllEnums(
          fileName: 'api',
          root: root,
        );

        final generator = SwaggerRequestsGenerator(options);
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(output, contains('roleListToJson(roles)'));
      },
    );
  });
}
