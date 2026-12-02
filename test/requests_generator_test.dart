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

    test(
      'uses OpenAPI 3 servers with variables and addBasePathToRequests without double slashes',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'servers': [
            {
              'url': 'https://{env}.example.com/api/v2',
              'variables': {
                'env': {'default': 'prod'},
              },
            },
          ],
          'paths': {
            '/users': {
              'get': {
                'responses': {
                  '200': {'description': 'OK'},
                },
              },
            },
          },
        });

        final generator = SwaggerRequestsGenerator(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            addBasePathToRequests: true,
          ),
        );
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(
          output,
          contains("Uri.parse('https://prod.example.com/api/v2')"),
        );
        expect(output, contains("path: '/api/v2/users'"));
      },
    );

    test('omits invalid empty Uri.parse when no server or host is defined', () {
      final root = SwaggerRoot.fromJson({
        'openapi': '3.0.0',
        'paths': {
          '/ping': {
            'get': {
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

      expect(output, isNot(contains("Uri.parse('https://')")));
      expect(output, contains('baseUrl: baseUrl'));
    });

    test(
      'respects useRequiredAttributeForHeaders, requestBody.required=false, and omits optionalBody on JSON body',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Payload': {
                'type': 'object',
                'properties': {
                  'name': {'type': 'string'},
                },
              },
            },
          },
          'paths': {
            '/items': {
              'post': {
                'parameters': [
                  {
                    'name': 'X-Req',
                    'in': 'header',
                    'required': true,
                    'schema': {'type': 'string'},
                  },
                ],
                'requestBody': {
                  'required': false,
                  'content': {
                    'application/json': {
                      'schema': {'\$ref': '#/components/schemas/Payload'},
                    },
                  },
                },
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json; charset=utf-8': {
                        'schema': {'\$ref': '#/components/schemas/Payload'},
                      },
                    },
                  },
                },
              },
            },
          },
        });

        final generator = SwaggerRequestsGenerator(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            useRequiredAttributeForHeaders: true,
          ),
        );
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(output, contains("@Header('X-Req') required String? xReq"));
        expect(output, contains('@Body() Payload? body'));
        expect(output, isNot(contains('@Body() required Payload? body')));
        expect(output, isNot(contains('optionalBody: true')));
      },
    );

    test(
      'sanitizes operationId, deduplicates method names, and filters non-class generatedMapping entries',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'StringList': {
                'type': 'array',
                'items': {'type': 'string'},
              },
            },
          },
          'paths': {
            '/a': {
              'get': {
                'operationId': 'get-item.v1',
                'description': 'Gets item A',
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {'type': 'string', 'format': 'date-time'},
                      },
                    },
                  },
                },
              },
            },
            '/b': {
              'get': {
                'operationId': 'get-item.v1',
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {'\$ref': '#/components/schemas/StringList'},
                      },
                    },
                  },
                },
              },
            },
          },
        });

        final generator = SwaggerRequestsGenerator(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            usePathForRequestNames: false,
          ),
        );
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(
          output,
          contains('Future<chopper.Response<DateTime>> getItemV1('),
        );
        expect(output, contains(r'getItemV1$('));
        expect(output, contains('///Gets item A'));
        expect(output, isNot(contains('DateTime.fromJsonFactory')));
        expect(output, isNot(contains('StringList.fromJsonFactory')));
      },
    );

    test(
      'withConverter=false omits generatedMapping.putIfAbsent and uses chopper.JsonConverter',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Pet': {
                'type': 'object',
                'properties': {
                  'name': {'type': 'string'},
                },
              },
            },
          },
          'paths': {
            '/pets': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {'\$ref': '#/components/schemas/Pet'},
                      },
                    },
                  },
                },
              },
            },
          },
        });

        final generator = SwaggerRequestsGenerator(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            withConverter: false,
          ),
        );
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(output, isNot(contains('generatedMapping.putIfAbsent')));
        expect(output, contains('chopper.JsonConverter()'));
      },
    );

    test(
      'matches responseOverrideValueMap method case-insensitively and supports Swagger 2 schemes & array ref params',
      () {
        final root = SwaggerRoot.fromJson({
          'swagger': '2.0',
          'host': 'api.petstore.io',
          'basePath': '/v2',
          'schemes': ['http', 'https'],
          'definitions': {
            'Status': {
              'type': 'string',
              'enum': ['open', 'closed'],
            },
          },
          'paths': {
            '/pets': {
              'get': {
                'parameters': [
                  {
                    'name': 'status',
                    'in': 'query',
                    'type': 'array',
                    'items': {'\$ref': '#/definitions/Status'},
                  },
                ],
                'responses': {
                  '200': {'description': 'OK'},
                },
              },
            },
          },
        });

        final generator = SwaggerRequestsGenerator(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            responseOverrideValueMap: [
              ResponseOverrideValueMap(
                url: '/pets',
                method: 'GET',
                overriddenValue: 'CustomPets',
              ),
            ],
          ),
        );
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(output, contains("Uri.parse('https://api.petstore.io/v2')"));
        expect(output, contains('Future<chopper.Response<CustomPets>>'));
        expect(output, contains('List<enums.Status>? status'));
      },
    );

    group('File upload patterns', () {
      test(
        'Swagger 2.0 formData file, array of files, companion fields, and urlencoded',
        () {
          final root = SwaggerRoot.fromJson({
            'swagger': '2.0',
            'consumes': ['multipart/form-data'],
            'paths': {
              '/upload': {
                'post': {
                  'parameters': [
                    {
                      'name': 'avatar',
                      'in': 'formData',
                      'required': true,
                      'type': 'file',
                    },
                    {
                      'name': 'gallery',
                      'in': 'formData',
                      'required': false,
                      'type': 'array',
                      'items': {'type': 'file'},
                    },
                    {
                      'name': 'description',
                      'in': 'formData',
                      'required': false,
                      'type': 'string',
                    },
                  ],
                  'responses': {
                    '200': {'description': 'OK'},
                  },
                },
              },
              '/login': {
                'post': {
                  'consumes': ['application/x-www-form-urlencoded'],
                  'parameters': [
                    {
                      'name': 'username',
                      'in': 'formData',
                      'required': true,
                      'type': 'string',
                    },
                  ],
                  'responses': {
                    '200': {'description': 'OK'},
                  },
                },
              },
            },
          });

          final generator = SwaggerRequestsGenerator(
            GeneratorOptions(
              inputFolder: 'lib/swaggers',
              outputFolder: 'lib/generated',
            ),
          );
          final output = generator.generate(
            swaggerRoot: root,
            className: 'ApiClient',
            fileName: 'api',
            allEnums: [],
          );

          expect(output, contains('@Multipart()'));
          expect(
            output,
            contains("@PartFile('avatar') required List<int> avatar"),
          );
          expect(
            output,
            contains("@PartFile('gallery') List<MultipartFile>? gallery"),
          );
          expect(output, contains("@Part('description') String? description"));
          expect(
            output,
            contains("headers: {contentTypeKey: formEncodedHeaders}"),
          );
          expect(
            output,
            contains("@Field('username') required String? username"),
          );
        },
      );

      test('Raw binary body uploads with custom binary_file_type', () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/bytes': {
              'post': {
                'requestBody': {
                  'required': true,
                  'content': {
                    'application/octet-stream': {
                      'schema': {'type': 'string', 'format': 'binary'},
                    },
                  },
                },
                'responses': {
                  '200': {'description': 'OK'},
                },
              },
            },
            '/image': {
              'put': {
                'requestBody': {
                  'required': false,
                  'content': {
                    'image/png': {
                      'schema': {'type': 'string', 'format': 'binary'},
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

        final generator = SwaggerRequestsGenerator(
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            binaryFileType: 'Stream<List<int>>',
          ),
        );
        final output = generator.generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: [],
        );

        expect(
          output,
          contains("headers: {contentTypeKey: 'application/octet-stream'}"),
        );
        expect(output, contains('@Body() required Stream<List<int>> body'));
        expect(output, contains("headers: {contentTypeKey: 'image/png'}"));
        expect(output, contains('@Body() Stream<List<int>>? body'));
      });

      test(
        'OpenAPI 3.1 contentMediaType, contentEncoding, and nullable multipart fields',
        () {
          final root = SwaggerRoot.fromJson({
            'openapi': '3.1.0',
            'paths': {
              '/media': {
                'post': {
                  'requestBody': {
                    'content': {
                      'multipart/form-data': {
                        'schema': {
                          'type': 'object',
                          'required': [
                            'doc',
                            'nullableAnyOf',
                            'nullableTypeArray',
                          ],
                          'properties': {
                            'doc': {
                              'type': 'string',
                              'contentMediaType': 'application/pdf',
                              'contentEncoding': 'binary',
                            },
                            'base64Field': {
                              'type': 'string',
                              'contentEncoding': 'base64',
                            },
                            'nullableAnyOf': {
                              'anyOf': [
                                {'type': 'string', 'format': 'binary'},
                                {'type': 'null'},
                              ],
                            },
                            'nullableTypeArray': {
                              'type': ['string', 'null'],
                              'format': 'binary',
                            },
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

          final generator = SwaggerRequestsGenerator(
            GeneratorOptions(
              inputFolder: 'lib/swaggers',
              outputFolder: 'lib/generated',
            ),
          );
          final output = generator.generate(
            swaggerRoot: root,
            className: 'ApiClient',
            fileName: 'api',
            allEnums: [],
          );

          expect(output, contains("@PartFile('doc') required List<int> doc"));
          expect(output, contains("@Part('base64Field') String? base64Field"));
          expect(
            output,
            contains("@PartFile('nullableAnyOf') List<int>? nullableAnyOf"),
          );
          expect(
            output,
            contains(
              "@PartFile('nullableTypeArray') List<int>? nullableTypeArray",
            ),
          );
        },
      );

      test(
        'Reusable components.requestBodies ref and binary property ref inside multipart',
        () {
          final root = SwaggerRoot.fromJson({
            'openapi': '3.0.0',
            'components': {
              'schemas': {
                'BinaryFile': {'type': 'string', 'format': 'binary'},
              },
              'requestBodies': {
                'InlineJsonBody': {
                  'required': true,
                  'content': {
                    'application/json': {
                      'schema': {
                        'type': 'object',
                        'properties': {
                          'id': {'type': 'string'},
                        },
                      },
                    },
                  },
                },
                'FileUploadBody': {
                  'required': true,
                  'content': {
                    'multipart/form-data': {
                      'schema': {
                        'type': 'object',
                        'required': ['primary'],
                        'properties': {
                          'primary': {
                            '\$ref': '#/components/schemas/BinaryFile',
                          },
                          'attachments': {
                            'type': 'array',
                            'items': {
                              '\$ref': '#/components/schemas/BinaryFile',
                            },
                          },
                        },
                      },
                    },
                  },
                },
              },
            },
            'paths': {
              '/ref-json': {
                'post': {
                  'requestBody': {
                    '\$ref': '#/components/requestBodies/InlineJsonBody',
                  },
                  'responses': {
                    '200': {'description': 'OK'},
                  },
                },
              },
              '/ref-upload': {
                'post': {
                  'requestBody': {
                    '\$ref': '#/components/requestBodies/FileUploadBody',
                  },
                  'responses': {
                    '200': {'description': 'OK'},
                  },
                },
              },
            },
          });

          final generator = SwaggerRequestsGenerator(
            GeneratorOptions(
              inputFolder: 'lib/swaggers',
              outputFolder: 'lib/generated',
            ),
          );
          final output = generator.generate(
            swaggerRoot: root,
            className: 'ApiClient',
            fileName: 'api',
            allEnums: [],
          );

          expect(
            output,
            contains('required InlineJsonBody\$RequestBody? body'),
          );
          expect(output, contains('@Multipart()'));
          expect(
            output,
            contains("@PartFile('primary') required List<int> primary"),
          );
          expect(
            output,
            contains(
              "@PartFile('attachments') List<MultipartFile>? attachments",
            ),
          );
        },
      );

      test(
        'multipart/mixed, encoding JSON part, dual-content companions, and additionalProperties PartFileMap',
        () {
          final root = SwaggerRoot.fromJson({
            'openapi': '3.0.0',
            'components': {
              'schemas': {
                'UploadMeta': {
                  'type': 'object',
                  'properties': {
                    'title': {'type': 'string'},
                  },
                },
              },
            },
            'paths': {
              '/mixed': {
                'post': {
                  'requestBody': {
                    'content': {
                      'multipart/mixed': {
                        'schema': {
                          'type': 'object',
                          'required': ['meta'],
                          'properties': {
                            'meta': {
                              '\$ref': '#/components/schemas/UploadMeta',
                            },
                            'asset': {'type': 'string'},
                            'note': {'type': 'string'},
                          },
                          'additionalProperties': {
                            'type': 'string',
                            'format': 'binary',
                          },
                        },
                        'encoding': {
                          'meta': {'contentType': 'application/json'},
                          'asset': {'contentType': 'image/png'},
                          'note': {'contentType': 'text/plain'},
                        },
                      },
                    },
                  },
                  'responses': {
                    '200': {'description': 'OK'},
                  },
                },
              },
              '/dynamic-only': {
                'post': {
                  'requestBody': {
                    'required': true,
                    'content': {
                      'multipart/form-data': {
                        'schema': {
                          'type': 'object',
                          'additionalProperties': {
                            'type': 'string',
                            'format': 'binary',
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
              '/dual': {
                'post': {
                  'requestBody': {
                    'content': {
                      'application/json': {
                        'schema': {'\$ref': '#/components/schemas/UploadMeta'},
                      },
                      'multipart/form-data': {
                        'schema': {
                          'type': 'object',
                          'required': ['file'],
                          'properties': {
                            'file': {'type': 'string', 'format': 'binary'},
                          },
                        },
                      },
                      'application/octet-stream': {
                        'schema': {'type': 'string', 'format': 'binary'},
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

          final generator = SwaggerRequestsGenerator(
            GeneratorOptions(
              inputFolder: 'lib/swaggers',
              outputFolder: 'lib/generated',
            ),
          );
          final output = generator.generate(
            swaggerRoot: root,
            className: 'ApiClient',
            fileName: 'api',
            allEnums: [],
          );

          // multipart/mixed with encoding & additionalProperties
          expect(output, contains('required UploadMeta meta'));
          expect(output, contains("@Part('meta') required String meta"));
          expect(output, contains('meta : jsonEncode(meta)'));
          expect(output, contains("@PartFile('asset') List<int>? asset"));
          expect(output, contains("@Part('note') String? note"));
          expect(output, contains('Map<String, List<int>>? files'));
          expect(
            output,
            contains('@PartFileMap() required List<PartValueFile> files'),
          );
          expect(
            output,
            contains(
              'files == null ? const <PartValueFile>[] : files!.entries.map((e) => PartValueFile<dynamic>(e.key, e.value)).toList()',
            ),
          );

          // additionalProperties-only multipart map
          expect(
            output,
            contains(
              'requestDynamicOnly({required Map<String, List<int>> files})',
            ),
          );
          expect(
            output,
            contains('@PartFileMap() required List<PartValueFile> files'),
          );

          // dual-content companion methods
          expect(output, contains('requestDual('));
          expect(output, contains('requestDualMultipart('));
          expect(output, contains('requestDualBinary('));
          expect(
            output,
            contains("headers: {contentTypeKey: 'application/octet-stream'}"),
          );
        },
      );
    });

    group('Enum path parameters', () {
      test('supports direct \$ref enum in path parameter', () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'OwnerType': {
                'type': 'string',
                'enum': ['DRIVER', 'MERCHANT'],
              },
            },
          },
          'paths': {
            '/wallet/{ownerType}/{ownerId}': {
              'get': {
                'parameters': [
                  {
                    'name': 'ownerType',
                    'in': 'path',
                    'required': true,
                    'schema': {'\$ref': '#/components/schemas/OwnerType'},
                  },
                  {
                    'name': 'ownerId',
                    'in': 'path',
                    'required': true,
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

        final enumsGen = SwaggerEnumsGeneratorV3(options);
        final allEnums = enumsGen.generateAllEnums(fileName: 'api', root: root);
        final output = SwaggerRequestsGenerator(options).generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(output, contains('required enums.OwnerType? ownerType'));
        expect(output, contains('ownerType : ownerType?.value?.toString()'));
        expect(output, contains("@Path('ownerType') required String? ownerType"));
      });

      test('supports allOf-wrapped enum \$ref in path parameter', () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'AttachmentPath': {
                'type': 'string',
                'enum': ['store', 'merchant'],
              },
              'AttachmentType': {
                'type': 'string',
                'enum': ['TIN', 'Image'],
              },
            },
          },
          'paths': {
            '/merchant/sale/file/{path}/{type}': {
              'post': {
                'parameters': [
                  {
                    'name': 'path',
                    'in': 'path',
                    'required': true,
                    'schema': {
                      'allOf': [
                        {'\$ref': '#/components/schemas/AttachmentPath'},
                      ],
                    },
                  },
                  {
                    'name': 'type',
                    'in': 'path',
                    'required': true,
                    'schema': {
                      'allOf': [
                        {'\$ref': '#/components/schemas/AttachmentType'},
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

        final enumsGen = SwaggerEnumsGeneratorV3(options);
        final allEnums = enumsGen.generateAllEnums(fileName: 'api', root: root);
        final output = SwaggerRequestsGenerator(options).generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: allEnums,
        );

        expect(output, contains('required enums.AttachmentPath? path'));
        expect(output, contains('required enums.AttachmentType? type'));
        expect(output, contains('path : path?.value?.toString()'));
        expect(output, contains('type : type?.value?.toString()'));
        expect(output, contains("@Path('path') required String? path"));
        expect(output, contains("@Path('type') required String? type"));
        expect(output, isNot(contains('Object? path')));
        expect(output, isNot(contains('Object? type')));
      });

      test(
        'supports oneOf and OpenAPI 3.1 nullable anyOf enum \$ref in path parameter',
        () {
          final root = SwaggerRoot.fromJson({
            'openapi': '3.1.0',
            'components': {
              'schemas': {
                'Scope': {
                  'type': 'string',
                  'enum': ['public', 'private'],
                },
                'Format': {
                  'type': 'string',
                  'enum': ['json', 'csv'],
                },
              },
            },
            'paths': {
              '/export/{scope}/{format}': {
                'get': {
                  'parameters': [
                    {
                      'name': 'scope',
                      'in': 'path',
                      'required': true,
                      'schema': {
                        'oneOf': [
                          {'\$ref': '#/components/schemas/Scope'},
                        ],
                      },
                    },
                    {
                      'name': 'format',
                      'in': 'path',
                      'required': true,
                      'schema': {
                        'anyOf': [
                          {'\$ref': '#/components/schemas/Format'},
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

          final enumsGen = SwaggerEnumsGeneratorV3(options);
          final allEnums = enumsGen.generateAllEnums(
            fileName: 'api',
            root: root,
          );
          final output = SwaggerRequestsGenerator(options).generate(
            swaggerRoot: root,
            className: 'ApiClient',
            fileName: 'api',
            allEnums: allEnums,
          );

          expect(output, contains('required enums.Scope? scope'));
          expect(output, contains('required enums.Format? format'));
          expect(output, contains('scope : scope?.value?.toString()'));
          expect(output, contains('format : format?.value?.toString()'));
          expect(output, contains("@Path('scope') required String? scope"));
          expect(output, contains("@Path('format') required String? format"));
        },
      );

      test(
        'aligns inline string and integer path enum names between enum and request generators',
        () {
          final root = SwaggerRoot.fromJson({
            'openapi': '3.0.0',
            'paths': {
              '/v1/item-groups/{item_type}/{version_num}': {
                'get': {
                  'parameters': [
                    {
                      'name': 'item_type',
                      'in': 'path',
                      'required': true,
                      'schema': {
                        'type': 'string',
                        'enum': ['book', 'music'],
                      },
                    },
                    {
                      'name': 'version_num',
                      'in': 'path',
                      'required': true,
                      'schema': {
                        'type': 'integer',
                        'enum': [1, 2],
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

          final enumsGen = SwaggerEnumsGeneratorV3(options);
          final allEnums = enumsGen.generateAllEnums(
            fileName: 'api',
            root: root,
          );
          final enumsOutput = enumsGen.generate(
            root: root,
            fileName: 'api',
            allEnums: allEnums,
          );
          final requestsOutput = SwaggerRequestsGenerator(options).generate(
            swaggerRoot: root,
            className: 'ApiClient',
            fileName: 'api',
            allEnums: allEnums,
          );

          expect(allEnums.length, 2);
          for (final enumModel in allEnums) {
            expect(enumsOutput, contains('enum ${enumModel.name}'));
            expect(requestsOutput, contains('enums.${enumModel.name}?'));
          }
          expect(
            requestsOutput,
            contains('itemType : itemType?.value?.toString()'),
          );
          expect(
            requestsOutput,
            contains('versionNum : versionNum?.value?.toString()'),
          );
          expect(
            requestsOutput,
            contains("@Path('item_type') required String? itemType"),
          );
          expect(
            requestsOutput,
            contains("@Path('version_num') required String? versionNum"),
          );
        },
      );

      test(
        'supports \$ref to components.parameters with inline enum in path parameter',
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

          final enumsGen = SwaggerEnumsGeneratorV3(options);
          final allEnums = enumsGen.generateAllEnums(
            fileName: 'api',
            root: root,
          );
          final requestsOutput = SwaggerRequestsGenerator(options).generate(
            swaggerRoot: root,
            className: 'ApiClient',
            fileName: 'api',
            allEnums: allEnums,
          );

          expect(allEnums.map((e) => e.name), ['RegionParam']);
          expect(requestsOutput, contains('required enums.RegionParam? region'));
          expect(
            requestsOutput,
            contains('region : region?.value?.toString()'),
          );
          expect(
            requestsOutput,
            contains("@Path('region') required String? region"),
          );
        },
      );
    });
  });
}
