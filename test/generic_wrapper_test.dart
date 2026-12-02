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
  });
}
