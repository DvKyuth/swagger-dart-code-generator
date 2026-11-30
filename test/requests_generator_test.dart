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

    test(
      'multipart single file and binary array respect requiredness and Chopper 8 types',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/upload': {
              'post': {
                'operationId': 'uploadFiles',
                'requestBody': {
                  'required': true,
                  'content': {
                    'multipart/form-data; charset=utf-8': {
                      'schema': {
                        'type': 'object',
                        'required': ['avatar'],
                        'properties': {
                          'avatar': {'type': 'string', 'format': 'binary'},
                          'profile-image': {
                            'type': 'string',
                            'format': 'binary',
                          },
                          'attachments[]': {
                            'type': 'array',
                            'items': {'type': 'string', 'format': 'binary'},
                          },
                          'default': {'type': 'string', 'format': 'binary'},
                          'caption': {'type': 'string'},
                        },
                      },
                    },
                  },
                },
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

        expect(output, contains('@Multipart()'));
        expect(output, isNot(contains('optionalBody: true')));
        expect(
          output,
          contains('@PartFile(\'avatar\') required List<int> avatar'),
        );
        expect(
          output,
          contains('@PartFile(\'profile-image\') List<int>? profileImage'),
        );
        expect(
          output,
          contains(
            '@PartFile(\'attachments[]\') List<MultipartFile>? attachments',
          ),
        );
        expect(output, isNot(contains('List<List<int>>')));
        expect(output, contains('@PartFile(\'default\') List<int>? \$default'));
        expect(output, contains('@Part(\'caption\') String? caption'));
      },
    );

    test(
      'multipart allOf schema merges properties instead of falling back to dummy file',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'BaseUpload': {
                'type': 'object',
                'required': ['file'],
                'properties': {
                  'file': {'type': 'string', 'format': 'binary'},
                },
              },
            },
          },
          'paths': {
            '/docs': {
              'post': {
                'operationId': 'uploadDoc',
                'requestBody': {
                  'content': {
                    'multipart/form-data': {
                      'schema': {
                        'allOf': [
                          {'\$ref': '#/components/schemas/BaseUpload'},
                          {
                            'type': 'object',
                            'required': ['title'],
                            'properties': {
                              'title': {'type': 'string'},
                            },
                          },
                        ],
                      },
                    },
                  },
                },
                'responses': {
                  '200': {'description': 'OK'},
                },
              },
            },
          },
        });

        final customOptions = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          multipartFileType: 'MultipartFile',
        );
        final generator = SwaggerRequestsGenerator(customOptions);
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(
          output,
          contains('@PartFile(\'file\') required MultipartFile file'),
        );
        expect(output, contains('@Part(\'title\') required String title'));
      },
    );

    test(
      'urlencoded schema with properties emits @Field and FormUrlEncodedConverter, not @Multipart',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/oauth/token': {
              'post': {
                'operationId': 'getToken',
                'requestBody': {
                  'required': true,
                  'content': {
                    'application/x-www-form-urlencoded': {
                      'schema': {
                        'type': 'object',
                        'required': ['grant_type'],
                        'properties': {
                          'grant_type': {'type': 'string'},
                          'scope': {'type': 'string'},
                        },
                      },
                    },
                  },
                },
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

        expect(output, isNot(contains('@Multipart()')));
        expect(
          output,
          contains(
            '@FactoryConverter(request: FormUrlEncodedConverter.requestFactory)',
          ),
        );
        expect(
          output,
          contains('headers: {contentTypeKey: formEncodedHeaders}'),
        );
        expect(
          output,
          contains('@Field(\'grant_type\') required String grantType'),
        );
        expect(output, contains('@Field(\'scope\') String? scope'));
      },
    );

    test(
      'urlencoded schema without properties uses urlencodedFileType as @Body',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/form': {
              'post': {
                'operationId': 'submitForm',
                'requestBody': {
                  'content': {
                    'application/x-www-form-urlencoded': {
                      'schema': {'type': 'object'},
                    },
                  },
                },
                'responses': {
                  '200': {'description': 'OK'},
                },
              },
            },
          },
        });

        final customOptions = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          urlencodedFileType: 'Map<String, dynamic>',
        );
        final generator = SwaggerRequestsGenerator(customOptions);
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(output, isNot(contains('@Multipart()')));
        expect(
          output,
          contains(
            '@FactoryConverter(request: FormUrlEncodedConverter.requestFactory)',
          ),
        );
        expect(output, contains('@Body() required Map<String, dynamic> body'));
      },
    );

    test(
      'multipart/form-data without schema does not throw during parsing',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/raw-upload': {
              'post': {
                'operationId': 'rawUpload',
                'requestBody': {
                  'content': {'multipart/form-data': <String, dynamic>{}},
                },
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

        expect(output, contains('@Multipart()'));
        expect(output, contains('@PartFile() required List<int> file'));
      },
    );

    test('multipart single file and binary array respect requiredness and Chopper 8 types', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'paths': {
          '/upload': {
            'post': {
              'operationId': 'uploadFiles',
              'requestBody': {
                'required': true,
                'content': {
                  'multipart/form-data; charset=utf-8': {
                    'schema': {
                      'type': 'object',
                      'required': ['avatar'],
                      'properties': {
                        'avatar': {'type': 'string', 'format': 'binary'},
                        'profile-image': {'type': 'string', 'format': 'binary'},
                        'attachments[]': {
                          'type': 'array',
                          'items': {'type': 'string', 'format': 'binary'},
                        },
                        'default': {'type': 'string', 'format': 'binary'},
                        'caption': {'type': 'string'},
                      },
                    },
                  },
                },
              },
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

      expect(output, contains('@Multipart()'));
      expect(output, isNot(contains('optionalBody: true')));
      expect(output, contains('@PartFile(\'avatar\') required List<int> avatar'));
      expect(
        output,
        contains('@PartFile(\'profile-image\') List<int>? profileImage'),
      );
      expect(
        output,
        contains('@PartFile(\'attachments[]\') List<MultipartFile>? attachments'),
      );
      expect(output, isNot(contains('List<List<int>>')));
      expect(output, contains('@PartFile(\'default\') List<int>? \$default'));
      expect(output, contains('@Part(\'caption\') String? caption'));
    });

    test('multipart allOf schema merges properties instead of falling back to dummy file', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'components': {
          'schemas': {
            'BaseUpload': {
              'type': 'object',
              'required': ['file'],
              'properties': {
                'file': {'type': 'string', 'format': 'binary'},
              },
            },
          },
        },
        'paths': {
          '/docs': {
            'post': {
              'operationId': 'uploadDoc',
              'requestBody': {
                'content': {
                  'multipart/form-data': {
                    'schema': {
                      'allOf': [
                        {'\$ref': '#/components/schemas/BaseUpload'},
                        {
                          'type': 'object',
                          'required': ['title'],
                          'properties': {
                            'title': {'type': 'string'},
                          },
                        },
                      ],
                    },
                  },
                },
              },
              'responses': {
                '200': {'description': 'OK'},
              },
            },
          },
        },
      });

      final customOptions = GeneratorOptions(
        inputFolder: 'lib/swaggers',
        outputFolder: 'lib/generated',
        multipartFileType: 'MultipartFile',
      );
      final generator = SwaggerRequestsGenerator(customOptions);
      final output = generator.generate(
        swaggerRoot: root,
        className: 'ApiClient',
        fileName: 'api',
        allEnums: [],
      );

      expect(output, contains('@PartFile(\'file\') required MultipartFile file'));
      expect(output, contains('@Part(\'title\') required String title'));
    });

    test('urlencoded schema with properties emits @Field and FormUrlEncodedConverter, not @Multipart', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'paths': {
          '/oauth/token': {
            'post': {
              'operationId': 'getToken',
              'requestBody': {
                'required': true,
                'content': {
                  'application/x-www-form-urlencoded': {
                    'schema': {
                      'type': 'object',
                      'required': ['grant_type'],
                      'properties': {
                        'grant_type': {'type': 'string'},
                        'scope': {'type': 'string'},
                      },
                    },
                  },
                },
              },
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

      expect(output, isNot(contains('@Multipart()')));
      expect(
        output,
        contains('@FactoryConverter(request: FormUrlEncodedConverter.requestFactory)'),
      );
      expect(output, contains('headers: {contentTypeKey: formEncodedHeaders}'));
      expect(output, contains('@Field(\'grant_type\') required String grantType'));
      expect(output, contains('@Field(\'scope\') String? scope'));
    });

    test('urlencoded schema without properties uses urlencodedFileType as @Body', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'paths': {
          '/form': {
            'post': {
              'operationId': 'submitForm',
              'requestBody': {
                'content': {
                  'application/x-www-form-urlencoded': {
                    'schema': {'type': 'object'},
                  },
                },
              },
              'responses': {
                '200': {'description': 'OK'},
              },
            },
          },
        },
      });

      final customOptions = GeneratorOptions(
        inputFolder: 'lib/swaggers',
        outputFolder: 'lib/generated',
        urlencodedFileType: 'Map<String, dynamic>',
      );
      final generator = SwaggerRequestsGenerator(customOptions);
      final output = generator.generate(
        swaggerRoot: root,
        className: 'ApiClient',
        fileName: 'api',
        allEnums: [],
      );

      expect(output, isNot(contains('@Multipart()')));
      expect(
        output,
        contains('@FactoryConverter(request: FormUrlEncodedConverter.requestFactory)'),
      );
      expect(output, contains('@Body() required Map<String, dynamic> body'));
    });

    test('multipart/form-data without schema does not throw during parsing', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'paths': {
          '/raw-upload': {
            'post': {
              'operationId': 'rawUpload',
              'requestBody': {
                'content': {
                  'multipart/form-data': <String, dynamic>{},
                },
              },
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

      expect(output, contains('@Multipart()'));
      expect(output, contains('@PartFile() required List<int> file'));
    });
  });
}
