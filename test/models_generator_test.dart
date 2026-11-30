import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v2/swagger_models_generator_v2.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_models_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

GeneratorOptions _defaultOptions({
  List<String> excludePaths = const [],
  List<String> includePaths = const [],
  List<String> cutFromModelNames = const [],
}) => GeneratorOptions(
  inputFolder: 'lib/swaggers',
  outputFolder: 'lib/generated',
  excludePaths: excludePaths,
  includePaths: includePaths,
  cutFromModelNames: cutFromModelNames,
);

void main() {
  group('SwaggerModelsGeneratorV3', () {
    test('generates basic-type array typedefs instead of List<Object>', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'components': {
          'schemas': {
            'StringList': {
              'type': 'array',
              'items': {'type': 'string'},
            },
            'IntList': {
              'type': 'array',
              'items': {'type': 'integer'},
            },
          },
        },
      });

      final generator = SwaggerModelsGeneratorV3(_defaultOptions());
      final output = generator.generate(
        root: root,
        fileName: 'api',
        allEnums: <EnumModel>[],
      );

      expect(output, contains('typedef StringList = List<String>;'));
      expect(output, contains('typedef IntList = List<int>;'));
      expect(output, isNot(contains('typedef StringList = List<Object>;')));
    });

    test('schema named "enum" does not suppress sibling model generation', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'components': {
          'schemas': {
            'enum': {
              'type': 'object',
              'properties': {
                'value': {'type': 'string'},
              },
            },
            'User': {
              'type': 'object',
              'properties': {
                'id': {'type': 'integer'},
                'name': {'type': 'string'},
              },
            },
          },
        },
      });

      final generator = SwaggerModelsGeneratorV3(_defaultOptions());
      final output = generator.generate(
        root: root,
        fileName: 'api',
        allEnums: <EnumModel>[],
      );

      expect(output, contains('class User'));
    });

    test('respects excludePaths and includePaths on URL path in responses', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'paths': {
          '/internal/health': {
            'get': {
              'responses': {
                '200': {
                  'description': 'OK',
                  'content': {
                    'application/json': {
                      'schema': {
                        'type': 'object',
                        'properties': {
                          'ok': {'type': 'boolean'},
                        },
                      },
                    },
                  },
                },
              },
            },
          },
          '/public/users': {
            'get': {
              'responses': {
                '200': {
                  'description': 'OK',
                  'content': {
                    'application/json': {
                      'schema': {
                        'type': 'object',
                        'properties': {
                          'username': {'type': 'string'},
                        },
                      },
                    },
                  },
                },
              },
            },
          },
        },
      });

      final generator = SwaggerModelsGeneratorV3(
        _defaultOptions(excludePaths: [r'^/internal/']),
      );
      final output = generator.generate(
        root: root,
        fileName: 'api',
        allEnums: <EnumModel>[],
      );

      expect(output, isNot(contains('InternalHealth')));
      expect(output, contains('PublicUsers'));
    });

    test('handles date-time format and reserved keyword properties', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'components': {
          'schemas': {
            'Event': {
              'type': 'object',
              'required': ['createdAt'],
              'properties': {
                'createdAt': {'type': 'string', 'format': 'date-time'},
                'finally': {'type': 'string'},
                'late': {'type': 'boolean'},
              },
            },
          },
        },
      });

      final generator = SwaggerModelsGeneratorV3(_defaultOptions());
      final output = generator.generate(
        root: root,
        fileName: 'api',
        allEnums: <EnumModel>[],
      );

      expect(output, contains('final DateTime createdAt;'));
      expect(output, contains(r'final String? $finally;'));
      expect(output, contains(r'final bool? $late;'));
    });

    test('merges nested allOf properties into model', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'components': {
          'schemas': {
            'BaseEntity': {
              'type': 'object',
              'properties': {
                'id': {'type': 'integer'},
              },
            },
            'AdminEntity': {
              'allOf': [
                {'\$ref': '#/components/schemas/BaseEntity'},
                {
                  'type': 'object',
                  'properties': {
                    'role': {'type': 'string'},
                  },
                },
              ],
            },
          },
        },
      });

      final generator = SwaggerModelsGeneratorV3(_defaultOptions());
      final output = generator.generate(
        root: root,
        fileName: 'api',
        allEnums: <EnumModel>[],
      );

      expect(output, contains('class AdminEntity'));
      expect(output, contains('final int? id;'));
      expect(output, contains('final String? role;'));
    });

    test('strips multiple cutFromModelNames patterns from model names', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'components': {
          'schemas': {
            'DbUsersModelsV3UserDto': {
              'type': 'object',
              'properties': {
                'id': {'type': 'integer'},
              },
            },
          },
        },
      });

      final generator = SwaggerModelsGeneratorV3(
        _defaultOptions(cutFromModelNames: ['DbUsersModelsV3', r'Dto$']),
      );
      final output = generator.generate(
        root: root,
        fileName: 'api',
        allEnums: <EnumModel>[],
      );

      expect(output, contains('class User'));
      expect(output, isNot(contains('DbUsersModelsV3UserDto')));
    });

    test(
      'GeneratorOptions.fromJson parses cut_from_model_names as list or string',
      () {
        final fromList = GeneratorOptions.fromJson({
          'input_folder': 'lib/swaggers',
          'output_folder': 'lib/generated',
          'cut_from_model_names': ['PrefixA', 'PrefixB'],
        });
        expect(fromList.cutFromModelNames, ['PrefixA', 'PrefixB']);

        final fromString = GeneratorOptions.fromJson({
          'input_folder': 'lib/swaggers',
          'output_folder': 'lib/generated',
          'cut_from_model_names': 'PrefixA',
        });
        expect(fromString.cutFromModelNames, ['PrefixA']);
      },
    );
  });

  group('SwaggerModelsGeneratorV2', () {
    test('generates V2 model class from definitions', () {
      final root = SwaggerRoot.fromJson({
        'swagger': '2.0',
        'definitions': {
          'Pet': {
            'type': 'object',
            'required': ['name'],
            'properties': {
              'name': {'type': 'string'},
              'age': {'type': 'integer'},
            },
          },
        },
      });

      final generator = SwaggerModelsGeneratorV2(_defaultOptions());
      final output = generator.generate(
        root: root,
        fileName: 'pet',
        allEnums: <EnumModel>[],
      );

      expect(output, contains('class Pet'));
      expect(output, contains('final String name;'));
      expect(output, contains('final int? age;'));
    });
  });
}
