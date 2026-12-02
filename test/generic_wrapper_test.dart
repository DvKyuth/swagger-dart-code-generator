import 'package:swagger_dart_code_generator/src/code_generators/enum_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/swagger_requests_generator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/v3/swagger_models_generator_v3.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

void main() {
  group('GenericWrapperAnalyzer & Codegen', () {
    test(
      'collapses single and nested generic wrappers into genericArgumentFactories classes and registers decoders',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'Error': {
                'type': 'object',
                'properties': {
                  'message': {'type': 'string'},
                },
              },
              'OrderDto': {
                'type': 'object',
                'properties': {
                  'id': {'type': 'string'},
                },
              },
              'IPaginateOfOrderDto': {
                'type': 'object',
                'properties': {
                  'pageIndex': {'type': 'integer'},
                  'items': {
                    'type': 'array',
                    'nullable': true,
                    'items': {'\$ref': '#/components/schemas/OrderDto'},
                  },
                },
              },
              'ResponseOfOrderDto': {
                'type': 'object',
                'required': ['data'],
                'properties': {
                  'success': {'type': 'boolean'},
                  'errors': {
                    'type': 'array',
                    'nullable': true,
                    'items': {'\$ref': '#/components/schemas/Error'},
                  },
                  'data': {'\$ref': '#/components/schemas/OrderDto'},
                },
              },
              'ResponseOfIPaginateOfOrderDto': {
                'type': 'object',
                'required': ['data'],
                'properties': {
                  'success': {'type': 'boolean'},
                  'errors': {
                    'type': 'array',
                    'nullable': true,
                    'items': {'\$ref': '#/components/schemas/Error'},
                  },
                  'data': {'\$ref': '#/components/schemas/IPaginateOfOrderDto'},
                },
              },
              'ResponseOfBoolean': {
                'type': 'object',
                'required': ['data'],
                'properties': {
                  'success': {'type': 'boolean'},
                  'errors': {
                    'type': 'array',
                    'nullable': true,
                    'items': {'\$ref': '#/components/schemas/Error'},
                  },
                  'data': {'type': 'boolean'},
                },
              },
            },
          },
          'paths': {
            '/orders/{id}': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          '\$ref': '#/components/schemas/ResponseOfOrderDto',
                        },
                      },
                    },
                  },
                },
              },
            },
            '/orders': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          '\$ref':
                              '#/components/schemas/ResponseOfIPaginateOfOrderDto',
                        },
                      },
                    },
                  },
                },
              },
            },
            '/orders/ping': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          '\$ref': '#/components/schemas/ResponseOfBoolean',
                        },
                      },
                    },
                  },
                },
              },
            },
          },
        });

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          genericWrappers: const [
            GenericWrapperConfig(
              name: 'ResponseOf',
              pattern: r'^ResponseOf(.+)$',
              genericField: 'data',
            ),
            GenericWrapperConfig(
              name: 'IPaginateOf',
              pattern: r'^IPaginateOf(.+)$',
              genericField: 'items',
              isList: true,
            ),
          ],
        );

        final wrappers = analyzeGenericWrappers(
          root: root,
          options: options,
          getValidatedClassName: (s) => s,
          enumNames: const {},
        );

        final models = SwaggerModelsGeneratorV3(options).generate(
          root: root,
          fileName: 'api',
          allEnums: <EnumModel>[],
          genericWrappers: wrappers,
        );

        expect(models, contains('class ResponseOf<T>'));
        expect(models, contains('class IPaginateOf<T>'));
        expect(models, contains('genericArgumentFactories: true'));
        expect(
          models,
          contains('String toString() => jsonEncode(toJson((v) => v));'),
        );
        expect(models, isNot(contains('class ResponseOfOrderDto')));
        expect(models, isNot(contains('class ResponseOfIPaginateOfOrderDto')));
        expect(models, isNot(contains('class IPaginateOfOrderDto')));

        final requests = SwaggerRequestsGenerator(options).generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: <EnumModel>[],
          genericWrappers: wrappers,
        );

        expect(
          requests,
          contains('Future<chopper.Response<ResponseOf<OrderDto>>>'),
        );
        expect(
          requests,
          contains(
            'Future<chopper.Response<ResponseOf<IPaginateOf<OrderDto>>>>',
          ),
        );
        expect(
          requests,
          contains('Future<chopper.Response<ResponseOf<bool>>>'),
        );
        expect(
          requests,
          contains(
            'generatedMapping.putIfAbsent(ResponseOf<IPaginateOf<OrderDto>>',
          ),
        );
      },
    );

    test(
      'resolves collapsed wrapper refs inside concrete models, respects reachableSchemaKeys, and emits optional toJsonT & full copyWith',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/orders': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          r'$ref':
                              '#/components/schemas/ResponseOfIPaginateOfOrderDto',
                        },
                      },
                    },
                  },
                },
              },
            },
            '/rating-issues': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          r'$ref':
                              '#/components/schemas/ResponseOfIPaginateOfRatingIssueDto',
                        },
                      },
                    },
                  },
                },
              },
            },
          },
          'components': {
            'schemas': {
              'OrderDto': {
                'type': 'object',
                'properties': {
                  'id': {'type': 'string'},
                },
              },
              'RatingIssueDto': {
                'type': 'object',
                'properties': {
                  'code': {'type': 'string'},
                },
              },
              'Error': {
                'type': 'object',
                'properties': {
                  'message': {'type': 'string'},
                },
              },
              'RatingError': {
                'type': 'object',
                'properties': {
                  'reason': {'type': 'string'},
                },
              },
              'IPaginateOfOrderDto': {
                'type': 'object',
                'properties': {
                  'pageIndex': {'type': 'integer'},
                  'hasNextPage': {'type': 'boolean'},
                  'items': {
                    'type': 'array',
                    'items': {r'$ref': '#/components/schemas/OrderDto'},
                  },
                },
              },
              'IPaginateOfRatingIssueDto': {
                'type': 'object',
                'properties': {
                  'pageIndex': {'type': 'integer'},
                  'hasNextPage': {'type': 'boolean'},
                  'items': {
                    'type': 'array',
                    'items': {r'$ref': '#/components/schemas/RatingIssueDto'},
                  },
                },
              },
              'ResponseOfIPaginateOfOrderDto': {
                'type': 'object',
                'required': ['data'],
                'properties': {
                  'success': {'type': 'boolean'},
                  'errors': {
                    'type': 'array',
                    'items': {r'$ref': '#/components/schemas/Error'},
                  },
                  'data': {r'$ref': '#/components/schemas/IPaginateOfOrderDto'},
                },
              },
              // Divergent outer envelope (uses RatingError instead of Error) -> kept concrete
              'ResponseOfIPaginateOfRatingIssueDto': {
                'type': 'object',
                'required': ['data'],
                'properties': {
                  'success': {'type': 'boolean'},
                  'errors': {
                    'type': 'array',
                    'items': {r'$ref': '#/components/schemas/RatingError'},
                  },
                  'data': {
                    r'$ref': '#/components/schemas/IPaginateOfRatingIssueDto',
                  },
                },
              },
              // Unreachable schema with optional/nullable data -> should not poison ResponseOf<T>.data
              'ResponseOfUnreachableDto': {
                'type': 'object',
                'properties': {
                  'success': {'type': 'boolean'},
                  'errors': {
                    'type': 'array',
                    'items': {r'$ref': '#/components/schemas/Error'},
                  },
                  'data': {'type': 'string', 'nullable': true},
                },
              },
            },
          },
        });

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          includePaths: const ['/orders', '/rating-issues'],
          genericWrappers: const [
            GenericWrapperConfig(
              name: 'ResponseOf',
              pattern: r'^ResponseOf(.+)$',
              genericField: 'data',
            ),
            GenericWrapperConfig(
              name: 'IPaginateOf',
              pattern: r'^IPaginateOf(.+)$',
              genericField: 'items',
              isList: true,
            ),
          ],
        );

        final gen = SwaggerModelsGeneratorV3(options);
        final wrappers = analyzeGenericWrappers(
          root: root,
          options: options,
          getValidatedClassName: gen.getValidatedClassName,
          enumNames: const {},
          reachableSchemaKeys: gen.getReachableSchemas(root).schemaKeys,
        );

        final models = gen.generate(
          root: root,
          fileName: 'api',
          allEnums: <EnumModel>[],
          genericWrappers: wrappers,
        );

        // Unreachable nullable schema did not make ResponseOf<T>.data nullable
        expect(models, contains('required this.data,'));
        expect(models, contains('final T data;'));

        // Concrete divergent wrapper references collapsed generic type, not removed class
        expect(models, contains('class ResponseOfIPaginateOfRatingIssueDto'));
        expect(models, contains('final IPaginateOf<RatingIssueDto> data;'));
        expect(models, isNot(contains('final IPaginateOfRatingIssueDto data;')));

        // Optional toJsonT
        expect(
          models,
          contains(
            'Map<String, dynamic> toJson([Object? Function(T value)? toJsonT])',
          ),
        );

        // copyWith includes all outer fields including the last one (hasNextPage)
        expect(models, contains('IPaginateOf<T> copyWith('));
        expect(models, contains('bool? hasNextPage,'));
        expect(models, contains('hasNextPage: hasNextPage ?? this.hasNextPage,'));
      },
    );

    test(
      'unwraps single-ref allOf in generic wrapper field (e.g. ResponseOf<MerchantStoreDetailDto>)',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/merchant/store': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          r'$ref':
                              '#/components/schemas/ResponseOfMerchantStoreDetailDto',
                        },
                      },
                    },
                  },
                },
              },
            },
          },
          'components': {
            'schemas': {
              'MerchantStoreDetailDto': {
                'type': 'object',
                'properties': {
                  'id': {'type': 'string'},
                },
              },
              'ResponseOfMerchantStoreDetailDto': {
                'type': 'object',
                'required': ['data'],
                'properties': {
                  'success': {'type': 'boolean'},
                  'data': {
                    'allOf': [
                      {r'$ref': '#/components/schemas/MerchantStoreDetailDto'},
                    ],
                  },
                },
              },
            },
          },
        });

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          genericWrappers: const [
            GenericWrapperConfig(
              name: 'ResponseOf',
              pattern: r'^ResponseOf(.+)$',
              genericField: 'data',
            ),
          ],
        );

        final wrappers = analyzeGenericWrappers(
          root: root,
          options: options,
          getValidatedClassName: (s) => s,
          enumNames: const {},
        );

        expect(
          wrappers
              .validatedNameToGenericType['ResponseOfMerchantStoreDetailDto']
              ?.toDartType(),
          equals('ResponseOf<MerchantStoreDetailDto>'),
        );
      },
    );

    test(
      'preserves per-schema nullability on non-list generic wrappers (ResponseOf<T> vs ResponseOf<T?>)',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'paths': {
            '/orders/{id}': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          r'$ref': '#/components/schemas/ResponseOfOrderDto',
                        },
                      },
                    },
                  },
                },
              },
            },
            '/orders/note': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          r'$ref': '#/components/schemas/ResponseOfNullableString',
                        },
                      },
                    },
                  },
                },
              },
            },
          },
          'components': {
            'schemas': {
              'OrderDto': {
                'type': 'object',
                'properties': {
                  'id': {'type': 'string'},
                },
              },
              'ResponseOfOrderDto': {
                'type': 'object',
                'required': ['data'],
                'properties': {
                  'success': {'type': 'boolean'},
                  'data': {r'$ref': '#/components/schemas/OrderDto'},
                },
              },
              'ResponseOfNullableString': {
                'type': 'object',
                'properties': {
                  'success': {'type': 'boolean'},
                  'data': {'type': 'string', 'nullable': true},
                },
              },
            },
          },
        });

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          genericWrappers: const [
            GenericWrapperConfig(
              name: 'ResponseOf',
              pattern: r'^ResponseOf(.+)$',
              genericField: 'data',
            ),
          ],
        );

        final wrappers = analyzeGenericWrappers(
          root: root,
          options: options,
          getValidatedClassName: (s) => s,
          enumNames: const {},
        );

        final models = SwaggerModelsGeneratorV3(options).generate(
          root: root,
          fileName: 'api',
          allEnums: <EnumModel>[],
          genericWrappers: wrappers,
        );
        expect(models, contains('required this.data,'));
        expect(models, contains('final T data;'));

        final requests = SwaggerRequestsGenerator(options).generate(
          swaggerRoot: root,
          className: 'ApiClient',
          fileName: 'api',
          allEnums: <EnumModel>[],
          genericWrappers: wrappers,
        );
        expect(
          requests,
          contains('Future<chopper.Response<ResponseOf<OrderDto>>>'),
        );
        expect(
          requests,
          contains('Future<chopper.Response<ResponseOf<String?>>>'),
        );
        expect(
          requests,
          contains(
            'generatedMapping.putIfAbsent(ResponseOf<String?>, () => (json) => ResponseOf<String?>.fromJson(json, (v) => v == null ? null : v as String));',
          ),
        );
      },
    );
  });
}
