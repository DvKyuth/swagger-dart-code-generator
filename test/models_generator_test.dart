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

  group('SwaggerModelsGenerator new features and bug fixes', () {
    test(
      'copyWith and copyWithWrapped handle Map<String, dynamic> and typed additionalProperties',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'OcrField': {
                'type': 'object',
                'properties': {
                  'text': {'type': 'string'},
                },
              },
              'Document': {
                'type': 'object',
                'properties': {
                  'rawMeta': {'type': 'object', 'additionalProperties': true},
                  'labels': {
                    'type': 'object',
                    'additionalProperties': {'type': 'string'},
                  },
                  'counts': {
                    'type': 'object',
                    'additionalProperties': {
                      'type': 'integer',
                      'nullable': true,
                    },
                  },
                  'fields': {
                    'type': 'object',
                    'additionalProperties': {
                      '\$ref': '#/components/schemas/OcrField',
                    },
                  },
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

        expect(output, contains('final Map<String, dynamic>? rawMeta;'));
        expect(output, contains('final Map<String, String>? labels;'));
        expect(output, contains('final Map<String, int?>? counts;'));
        expect(output, contains('final Map<String, OcrField>? fields;'));
        expect(output, contains('rawMeta: rawMeta ?? this.rawMeta'));
        expect(output, contains('labels: labels ?? this.labels'));
        expect(
          output,
          contains('rawMeta: (rawMeta != null ? rawMeta.value : this.rawMeta)'),
        );
      },
    );

    test('supports OpenAPI 3.1 nullable anyOf and oneOf unions', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.1.0',
        'components': {
          'schemas': {
            'Tag': {
              'type': 'object',
              'properties': {
                'label': {'type': 'string'},
              },
            },
            'Item': {
              'type': 'object',
              'required': ['title', 'tag', 'scores'],
              'properties': {
                'title': {
                  'anyOf': [
                    {'type': 'string'},
                    {'type': 'null'},
                  ],
                },
                'tag': {
                  'oneOf': [
                    {'\$ref': '#/components/schemas/Tag'},
                    {'type': 'null'},
                  ],
                },
                'scores': {
                  'anyOf': [
                    {
                      'type': 'array',
                      'items': {'type': 'integer'},
                    },
                    {'type': 'null'},
                  ],
                },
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

      expect(output, contains('final String? title;'));
      expect(output, contains('final Tag? tag;'));
      expect(output, contains('final List<int>? scores;'));
    });

    test(
      'handles duplicate sanitized field names, leading-digit names, and constructor parity',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Edge': {
                'type': 'object',
                'properties': {
                  'foo_bar': {'type': 'string'},
                  'foo-bar': {'type': 'string'},
                  '1abc': {'type': 'integer'},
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

        expect(output, contains('this.fooBar,'));
        expect(output, contains(r'this.$fooBar,'));
        expect(output, contains(r'this.$1abc,'));
        expect(output, contains('final String? fooBar;'));
        expect(output, contains(r'final String? $fooBar;'));
        expect(output, contains(r'final int? $1abc;'));
      },
    );

    test(
      'supports top-level ref typedefs, date format, custom scalars, defaultValuesMap, and generateToJsonFor',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'AliasUser': {'\$ref': '#/components/schemas/User'},
              'User': {
                'type': 'object',
                'required': ['id', 'birthDate'],
                'properties': {
                  'id': {'type': 'string', 'format': 'uuid'},
                  'birthDate': {'type': 'string', 'format': 'date'},
                  'score': {'type': 'number'},
                  'tags': {
                    'type': 'array',
                    'items': {'type': 'string'},
                  },
                },
              },
              'OnlyFromJson': {
                'type': 'object',
                'properties': {
                  'name': {'type': 'string'},
                },
              },
            },
          },
        });

        final customOptions = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          scalars: {
            'uuid': CustomScalar(type: 'Uuid', deserialize: 'Uuid.parse'),
          },
          defaultValuesMap: [
            DefaultValueMap(typeName: 'double', defaultValue: '0.0'),
            DefaultValueMap(typeName: 'List<String>', defaultValue: '[]'),
          ],
          generateToJsonFor: ['User'],
          overrideToString: true,
        );

        final generator = SwaggerModelsGeneratorV3(customOptions);
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: <EnumModel>[],
        );

        expect(output, contains('typedef AliasUser = User;'));
        expect(output, contains(r'@_$UuidJsonConverter()'));
        expect(output, contains('final Uuid id;'));
        expect(output, contains('toJson: _dateToJson'));
        expect(output, contains('final DateTime birthDate;'));
        expect(output, contains('defaultValue: 0.0'));
        expect(output, contains('createToJson: false'));
        expect(output, isNot(contains('OnlyFromJsonToJson')));
      },
    );

    test(
      'includePaths filters response inline models and does not mutate input root',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/v1/keep': {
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
            '/v1/drop': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          'type': 'object',
                          'properties': {
                            'no': {'type': 'boolean'},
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
          _defaultOptions(includePaths: [r'^/v1/keep$']),
        );
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: <EnumModel>[],
        );

        expect(output, contains('V1KeepGet\$Response'));
        expect(output, isNot(contains('V1DropGet\$Response')));
        expect(root.definitions, isEmpty);
      },
    );

    test(
      'prunes unused schemas, requestBodies, responses, and enums when includePaths or excludePaths is set',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'KeepReq': {
                'type': 'object',
                'properties': {
                  'nested': {'\$ref': '#/components/schemas/TransitiveChild'},
                  'status': {'\$ref': '#/components/schemas/KeepEnum'},
                },
              },
              'TransitiveChild': {
                'type': 'object',
                'allOf': [
                  {'\$ref': '#/components/schemas/AllOfBase'},
                ],
                'additionalProperties': {
                  '\$ref': '#/components/schemas/MapValue',
                },
              },
              'AllOfBase': {
                'type': 'object',
                'properties': {
                  'selfRef': {'\$ref': '#/components/schemas/AllOfBase'},
                },
              },
              'MapValue': {
                'type': 'object',
                'properties': {
                  'val': {'type': 'string'},
                },
              },
              'KeepEnum': {
                'type': 'string',
                'enum': ['active', 'inactive'],
              },
              'OverrideModel': {
                'type': 'object',
                'properties': {
                  'custom': {'type': 'string'},
                },
              },
              'DropOnlyModel': {
                'type': 'object',
                'properties': {
                  'unused': {'\$ref': '#/components/schemas/DropEnum'},
                },
              },
              'DropEnum': {
                'type': 'string',
                'enum': ['dead', 'gone'],
              },
            },
            'requestBodies': {
              'KeepBody': {
                'content': {
                  'application/json': {
                    'schema': {'\$ref': '#/components/schemas/KeepReq'},
                  },
                },
              },
              'DropBody': {
                'content': {
                  'application/json': {
                    'schema': {'\$ref': '#/components/schemas/DropOnlyModel'},
                  },
                },
              },
            },
            'responses': {
              'KeepResp': {
                'description': 'OK',
                'content': {
                  'application/json': {
                    'schema': {'\$ref': '#/components/schemas/TransitiveChild'},
                  },
                },
              },
              'DropResp': {
                'description': 'Dropped',
                'content': {
                  'application/json': {
                    'schema': {'\$ref': '#/components/schemas/DropOnlyModel'},
                  },
                },
              },
            },
          },
          'paths': {
            '/v1/keep': {
              'post': {
                'requestBody': {'\$ref': '#/components/requestBodies/KeepBody'},
                'responses': {
                  '200': {'\$ref': '#/components/responses/KeepResp'},
                },
              },
            },
            '/v1/drop': {
              'post': {
                'requestBody': {
                  'content': {
                    'application/json': {
                      'schema': {
                        'type': 'object',
                        'properties': {
                          'dropField': {'type': 'string'},
                        },
                      },
                    },
                  },
                },
                'responses': {
                  '200': {'\$ref': '#/components/responses/DropResp'},
                },
              },
            },
          },
        });

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          includePaths: [r'^/v1/keep$'],
          responseOverrideValueMap: [
            ResponseOverrideValueMap(
              url: '/v1/keep',
              method: 'POST',
              overriddenValue: 'OverrideModel',
            ),
          ],
        );

        final generator = SwaggerModelsGeneratorV3(options);
        final output = generator.generate(
          root: root,
          fileName: 'api',
          allEnums: <EnumModel>[],
        );

        expect(output, contains('class KeepReq'));
        expect(output, contains('class TransitiveChild'));
        expect(output, contains('class AllOfBase'));
        expect(output, contains('class MapValue'));
        expect(output, contains('class OverrideModel'));
        expect(output, isNot(contains('DropOnlyModel')));
        expect(output, isNot(contains('DropBody')));
        expect(output, isNot(contains('DropResp')));
        expect(output, isNot(contains('V1DropPost\$RequestBody')));

        // Explicit pruneUnusedModels: false keeps all schemas
        final disabledOptions = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          includePaths: [r'^/v1/keep$'],
          pruneUnusedModels: false,
        );
        final disabledOutput = SwaggerModelsGeneratorV3(
          disabledOptions,
        ).generate(root: root, fileName: 'api', allEnums: <EnumModel>[]);
        expect(disabledOutput, contains('class DropOnlyModel'));
      },
    );

    test(
      'Swagger 2.0 prunes unused definitions and pruneUnusedModels=true prunes without path filters',
      () {
        final root = SwaggerRoot.fromJson({
          'swagger': '2.0',
          'definitions': {
            'UsedDef': {
              'type': 'object',
              'properties': {
                'id': {'type': 'integer'},
              },
            },
            'UnusedDef': {
              'type': 'object',
              'properties': {
                'secret': {'type': 'string'},
              },
            },
          },
          'paths': {
            '/used': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'schema': {'\$ref': '#/definitions/UsedDef'},
                  },
                },
              },
            },
          },
        });

        final output = SwaggerModelsGeneratorV2(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            pruneUnusedModels: true,
          ),
        ).generate(root: root, fileName: 'api', allEnums: <EnumModel>[]);

        expect(output, contains('class UsedDef'));
        expect(output, isNot(contains('UnusedDef')));
      },
    );
  });
}
