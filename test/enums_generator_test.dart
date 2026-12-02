import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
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

  group('EnumModel edge cases and JSON helpers', () {
    test(
      'getValidatedEnumFieldName strips invalid chars, escapes enum reserved words, and handles short x-enumNames',
      () {
        final field1 = EnumModel.getValidatedEnumFieldName(
          'a|b)c',
          'a|b)c',
          false,
          const <String>[],
        );
        expect(field1, equals(r"aBC('a|b)c')"));

        final fieldValues = EnumModel.getValidatedEnumFieldName(
          'values',
          'values',
          false,
          const <String>[],
        );
        expect(fieldValues, equals(r"$values('values')"));

        final fieldIndex = EnumModel.getValidatedEnumFieldName(
          'index',
          'index',
          false,
          const <String>[],
        );
        expect(fieldIndex, equals(r"$index('index')"));

        const model = EnumModel(
          name: 'ShortNames',
          values: ['first', 'second'],
          isInteger: false,
          enumNames: ['onlyOne'],
        );
        final rendered = model.toString();
        expect(rendered, contains('onlyone('));
        expect(rendered, contains('second('));
      },
    );

    test(
      'generateFromJsonToJson handles null/defaultValue, integer lists, whereNotNull, and case-insensitive mode',
      () {
        const intModel = EnumModel(
          name: 'Code',
          values: ['1', '2'],
          isInteger: true,
          enumNames: [],
        );
        final intJson = intModel.generateFromJsonToJson(true);
        expect(
          intJson,
          contains(
            'if (code == null) {\n    return defaultValue ?? enums.Code.swaggerGeneratedUnknown;',
          ),
        );
        expect(intJson, contains('e.value != null && e.value == code'));
        expect(intJson, contains('.map((e) => codeFromJson(e))'));
        expect(intJson, contains('.map((e) => e.value).whereNotNull()'));

        const strModel = EnumModel(
          name: 'Mode',
          values: ['fast', 'slow'],
          isInteger: false,
          enumNames: [],
        );
        final ciJson = strModel.generateFromJsonToJson(false);
        expect(
          ciJson,
          contains('e.value != null && e.value.toString().toLowerCase()'),
        );
        expect(ciJson, contains('.map((e) => modeFromJson(e?.toString()))'));
      },
    );

    test(
      'discovers allOf enums, typeless enums, x-ms-enum, nullable enums, and respects excludePaths',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Base': {
                'type': 'object',
                'properties': {
                  'kind': {
                    'enum': ['a', 'b', null],
                  },
                },
              },
              'Child': {
                'allOf': [
                  {'\$ref': '#/components/schemas/Base'},
                  {
                    'type': 'object',
                    'properties': {
                      'tier': {
                        'type': 'string',
                        'x-ms-enum': {
                          'values': [
                            {'value': 'free'},
                            {'value': 'pro'},
                          ],
                        },
                      },
                    },
                  },
                ],
              },
            },
          },
          'paths': {
            '/public/child': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {'\$ref': '#/components/schemas/Child'},
                      },
                    },
                  },
                },
              },
            },
            '/internal/test': {
              'get': {
                'parameters': [
                  {
                    'name': 'state',
                    'in': 'query',
                    'schema': {
                      'type': 'string',
                      'enum': ['hidden'],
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

        final generator = SwaggerEnumsGeneratorV3(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            excludePaths: [r'^/internal/'],
          ),
        );
        final allEnums = generator.generateAllEnums(
          fileName: 'api',
          root: root,
        );
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(output, contains('enum BaseKind'));
        expect(output, contains('enum ChildTier'));
        expect(output, isNot(contains('InternalTestGetState')));
      },
    );
  });

  group('EnumModel edge cases and JSON helpers', () {
    test(
      'getValidatedEnumFieldName strips invalid chars, escapes enum reserved words, and handles short x-enumNames',
      () {
        final field1 = EnumModel.getValidatedEnumFieldName(
          'a|b)c',
          'a|b)c',
          false,
          const <String>[],
        );
        expect(field1, equals(r"aBC('a|b)c')"));

        final fieldValues = EnumModel.getValidatedEnumFieldName(
          'values',
          'values',
          false,
          const <String>[],
        );
        expect(fieldValues, equals(r"$values('values')"));

        final fieldIndex = EnumModel.getValidatedEnumFieldName(
          'index',
          'index',
          false,
          const <String>[],
        );
        expect(fieldIndex, equals(r"$index('index')"));

        const model = EnumModel(
          name: 'ShortNames',
          values: ['first', 'second'],
          isInteger: false,
          enumNames: ['onlyOne'],
        );
        final rendered = model.toString();
        expect(rendered, contains('onlyone('));
        expect(rendered, contains('second('));
      },
    );

    test(
      'generateFromJsonToJson handles null/defaultValue, integer lists, whereNotNull, and case-insensitive mode',
      () {
        const intModel = EnumModel(
          name: 'Code',
          values: ['1', '2'],
          isInteger: true,
          enumNames: [],
        );
        final intJson = intModel.generateFromJsonToJson(true);
        expect(
          intJson,
          contains(
            'if (code == null) {\n    return defaultValue ?? enums.Code.swaggerGeneratedUnknown;',
          ),
        );
        expect(intJson, contains('e.value != null && e.value == code'));
        expect(intJson, contains('.map((e) => codeFromJson(e))'));
        expect(intJson, contains('.map((e) => e.value).whereNotNull()'));

        const strModel = EnumModel(
          name: 'Mode',
          values: ['fast', 'slow'],
          isInteger: false,
          enumNames: [],
        );
        final ciJson = strModel.generateFromJsonToJson(false);
        expect(
          ciJson,
          contains('e.value != null && e.value.toString().toLowerCase()'),
        );
        expect(ciJson, contains('.map((e) => modeFromJson(e?.toString()))'));
      },
    );

    test(
      'discovers allOf enums, typeless enums, x-ms-enum, nullable enums, and respects excludePaths',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Base': {
                'type': 'object',
                'properties': {
                  'kind': {
                    'enum': ['a', 'b', null],
                  },
                },
              },
              'Child': {
                'allOf': [
                  {'\$ref': '#/components/schemas/Base'},
                  {
                    'type': 'object',
                    'properties': {
                      'tier': {
                        'type': 'string',
                        'x-ms-enum': {
                          'values': [
                            {'value': 'free'},
                            {'value': 'pro'},
                          ],
                        },
                      },
                    },
                  },
                ],
              },
            },
          },
          'paths': {
            '/public/child': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {'\$ref': '#/components/schemas/Child'},
                      },
                    },
                  },
                },
              },
            },
            '/internal/test': {
              'get': {
                'parameters': [
                  {
                    'name': 'state',
                    'in': 'query',
                    'schema': {
                      'type': 'string',
                      'enum': ['hidden'],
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

        final generator = SwaggerEnumsGeneratorV3(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            excludePaths: [r'^/internal/'],
          ),
        );
        final allEnums = generator.generateAllEnums(
          fileName: 'api',
          root: root,
        );
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(output, contains('enum BaseKind'));
        expect(output, contains('enum ChildTier'));
        expect(output, isNot(contains('InternalTestGetState')));
      },
    );

    test(
      'discovers inline string and integer enums in path parameters including wrapped schemas',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.1.0',
          'paths': {
            '/items/{category}/{tier}': {
              'get': {
                'parameters': [
                  {
                    'name': 'category',
                    'in': 'path',
                    'required': true,
                    'schema': {
                      'allOf': [
                        {
                          'type': 'string',
                          'enum': ['books', 'games'],
                        },
                      ],
                    },
                  },
                  {
                    'name': 'tier',
                    'in': 'path',
                    'required': true,
                    'schema': {
                      'anyOf': [
                        {
                          'type': 'integer',
                          'enum': [1, 2],
                        },
                        {'type': 'null'},
                      ],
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

        final generator = SwaggerEnumsGeneratorV3(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
          ),
        );
        final allEnums = generator.generateAllEnums(
          fileName: 'api',
          root: root,
        );
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(allEnums.length, 2);
        expect(output, contains('enum ItemsCategoryTierGetCategory'));
        expect(output, contains('enum ItemsCategoryTierGetTier'));
        expect(output, contains("books('books')"));
        expect(output, contains('value_1(1)'));
      },
    );

    test(
      'does not emit duplicate per-endpoint enum for \$ref to components.parameters in path',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'parameters': {
              'RegionParam': {
                'name': 'region',
                'in': 'path',
                'required': true,
                'schema': {
                  'type': 'string',
                  'enum': ['us', 'eu'],
                },
              },
            },
          },
          'paths': {
            '/stores/{region}': {
              'get': {
                'parameters': [
                  {'\$ref': '#/components/parameters/RegionParam'},
                ],
                'responses': {
                  '200': {'description': 'OK'},
                },
              },
            },
          },
        });

        final generator = SwaggerEnumsGeneratorV3(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
          ),
        );
        final allEnums = generator.generateAllEnums(
          fileName: 'api',
          root: root,
        );
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(allEnums.map((e) => e.name), ['RegionParam']);
        expect(output, contains('enum RegionParam'));
        expect(output, isNot(contains('StoresRegionGetRegion')));
      },
    );
  });
}
