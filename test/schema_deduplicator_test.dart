import 'package:swagger_dart_code_generator/src/code_generators/schema_deduplicator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';

void main() {
  group('SchemaDeduplicator', () {
    test(
      'resolves user-defined child types bottom-up before merging parent models',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'ExpressAddressDto': {
                'type': 'object',
                'required': ['city'],
                'properties': {
                  'city': {'type': 'string'},
                },
              },
              'DriverAddressDto': {
                'type': 'object',
                'required': ['city'],
                'properties': {
                  'city': {'type': 'string'},
                },
              },
              'ExpressOrderDto': {
                'type': 'object',
                'required': ['address', 'items'],
                'properties': {
                  'address': {
                    '\$ref': '#/components/schemas/ExpressAddressDto',
                  },
                  'items': {
                    'type': 'array',
                    'items': {
                      '\$ref': '#/components/schemas/ExpressAddressDto',
                    },
                  },
                },
              },
              'DriverOrderDto': {
                'type': 'object',
                'required': ['address', 'items'],
                'properties': {
                  'address': {'\$ref': '#/components/schemas/DriverAddressDto'},
                  'items': {
                    'type': 'array',
                    'items': {'\$ref': '#/components/schemas/DriverAddressDto'},
                  },
                },
              },
            },
          },
          'paths': {
            '/express/orders': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          '\$ref': '#/components/schemas/ExpressOrderDto',
                        },
                      },
                    },
                  },
                },
              },
            },
            '/driver/orders': {
              'get': {
                'responses': {
                  '200': {
                    'description': 'OK',
                    'content': {
                      'application/json': {
                        'schema': {
                          '\$ref': '#/components/schemas/DriverOrderDto',
                        },
                      },
                    },
                  },
                },
              },
            },
          },
        });

        final result = normalizeSchemas(
          root,
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            deduplicatePrefixes: ['Express', 'Driver'],
          ),
        );

        final schemas = result.root.components!.schemas;
        expect(schemas.keys, containsAll(['AddressDto', 'OrderDto']));
        expect(schemas.keys, isNot(contains('ExpressAddressDto')));
        expect(schemas.keys, isNot(contains('DriverAddressDto')));
        expect(schemas.keys, isNot(contains('ExpressOrderDto')));
        expect(schemas.keys, isNot(contains('DriverOrderDto')));

        final orderProps = schemas['OrderDto']!.properties;
        expect(
          orderProps['address']!.ref,
          equals('#/components/schemas/AddressDto'),
        );
        expect(
          orderProps['items']!.items!.ref,
          equals('#/components/schemas/AddressDto'),
        );
      },
    );

    test(
      'merges compatible same-base-name schemas with optional extra fields and rejects mismatched field types',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              // Compatible superset pair: TranslationDto
              'ExpressTranslationDto': {
                'type': 'object',
                'required': ['field', 'locale', 'value'],
                'properties': {
                  'id': {'type': 'string'},
                  'field': {'type': 'string'},
                  'locale': {'type': 'string'},
                  'value': {'type': 'string'},
                },
              },
              'DriverTranslationDto': {
                'type': 'object',
                'required': ['field', 'locale', 'value'],
                'properties': {
                  'field': {'type': 'string'},
                  'locale': {'type': 'string'},
                  'value': {'type': 'string'},
                },
              },
              // Incompatible pair: PriceDto (amount int vs string)
              'ExpressPriceDto': {
                'type': 'object',
                'required': ['amount', 'currency'],
                'properties': {
                  'amount': {'type': 'integer'},
                  'currency': {'type': 'string'},
                },
              },
              'FoodPriceDto': {
                'type': 'object',
                'required': ['amount', 'currency'],
                'properties': {
                  'amount': {'type': 'string'},
                  'currency': {'type': 'string'},
                },
              },
              // Low-overlap pair: MerchantAddressDto should stay separate
              'ExpressAddressDto': {
                'type': 'object',
                'properties': {
                  'street': {'type': 'string'},
                  'city': {'type': 'string'},
                  'zip': {'type': 'string'},
                  'country': {'type': 'string'},
                  'lat': {'type': 'number'},
                  'lng': {'type': 'number'},
                },
              },
              'MerchantAddressDto': {
                'type': 'object',
                'properties': {
                  'fullText': {'type': 'string'},
                  'lat': {'type': 'number'},
                },
              },
            },
          },
        });

        final result = normalizeSchemas(
          root,
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            deduplicatePrefixes: ['Express', 'Driver', 'Food', 'Merchant'],
            mergeCompatibleModels: true,
            minSharedFieldsRatio: 0.5,
          ),
        );

        final schemas = result.root.components!.schemas;
        // TranslationDto merged with optional nullable 'id'
        expect(schemas.keys, contains('TranslationDto'));
        expect(schemas.keys, isNot(contains('ExpressTranslationDto')));
        expect(schemas.keys, isNot(contains('DriverTranslationDto')));
        final mergedTranslation = schemas['TranslationDto']!;
        expect(mergedTranslation.required, isNot(contains('id')));
        expect(mergedTranslation.properties['id']!.isNullable, isTrue);

        // PriceDto rejected due to int vs string mismatch
        expect(schemas.keys, containsAll(['ExpressPriceDto', 'FoodPriceDto']));

        // MerchantAddressDto kept separate due to low overlap (< 0.5)
        expect(
          schemas.keys,
          containsAll(['ExpressAddressDto', 'MerchantAddressDto']),
        );
      },
    );

    test(
      'sub-clusters enums by value set, supports explicit schemaAliases, and handles cyclic refs',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'PayByEnum': {
                'type': 'string',
                'enum': ['sender', 'receiver'],
              },
              'FoodPayByEnum': {
                'type': 'string',
                'enum': ['sender', 'receiver'],
              },
              'DriverPayByEnum': {
                'type': 'string',
                'enum': ['sender', 'receiver', 'driver'],
              },
              'ExpressNode': {
                'type': 'object',
                'properties': {
                  'children': {
                    'type': 'array',
                    'items': {'\$ref': '#/components/schemas/ExpressNode'},
                  },
                },
              },
              'DriverNode': {
                'type': 'object',
                'properties': {
                  'children': {
                    'type': 'array',
                    'items': {'\$ref': '#/components/schemas/DriverNode'},
                  },
                },
              },
            },
          },
        });

        final result = normalizeSchemas(
          root,
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            deduplicatePrefixes: ['Food', 'Driver', 'Express'],
            schemaAliases: {r'^(Express|Driver)Node$': 'TreeNode'},
          ),
        );

        final schemas = result.root.components!.schemas;
        expect(schemas.keys, contains('PayByEnum'));
        expect(schemas.keys, isNot(contains('FoodPayByEnum')));
        expect(schemas.keys, contains('DriverPayByEnum'));
        expect(schemas.keys, contains('TreeNode'));
        expect(
          schemas['TreeNode']!.properties['children']!.items!.ref,
          equals('#/components/schemas/TreeNode'),
        );
      },
    );
  });
}
