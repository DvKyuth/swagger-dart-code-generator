import 'dart:convert';

import 'package:dart_style/dart_style.dart';
import 'package:swagger_dart_code_generator/src/extensions/yaml_extensions.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_code_generator.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  final formatter = DartFormatter(
    languageVersion: DartFormatter.latestLanguageVersion,
  );
  final options = GeneratorOptions(
    inputFolder: 'lib/swaggers',
    outputFolder: 'lib/generated',
  );
  final codeGenerator = SwaggerCodeGenerator();

  test(
    'end-to-end OpenAPI v2 JSON generation produces valid formattable Dart',
    () {
      const v2Json = '''
{
  "swagger": "2.0",
  "info": {"title": "Pet Store", "version": "1.0.0"},
  "paths": {
    "/pets": {
      "get": {
        "operationId": "listPets",
        "responses": {
          "200": {
            "description": "A list of pets",
            "schema": {
              "type": "array",
              "items": {"\$ref": "#/definitions/Pet"}
            }
          }
        }
      }
    }
  },
  "definitions": {
    "Pet": {
      "type": "object",
      "required": ["id", "name"],
      "properties": {
        "id": {"type": "integer"},
        "name": {"type": "string"},
        "status": {"type": "string", "enum": ["available", "sold"]}
      }
    }
  }
}
''';

      final root = SwaggerRoot.fromJson(
        jsonDecode(v2Json) as Map<String, dynamic>,
      );
      final allEnums = codeGenerator.generateAllEnums(
        root: root,
        fileName: 'pet_store',
        options: options,
      );
      final models = codeGenerator.generateModels(
        root,
        'pet_store',
        options,
        allEnums,
      );
      final enums = codeGenerator.generateEnums(
        root,
        'pet_store',
        allEnums,
        options,
      );
      final requests = codeGenerator.generateRequests(
        root,
        'PetStore',
        'pet_store',
        options,
        allEnums,
      );
      final imports = codeGenerator.generateImportsContent(
        'pet_store',
        models.contains('@JsonSerializable'),
        options.buildOnlyModels,
        enums.isNotEmpty,
        options.separateModels,
        options,
      );

      final fullFile = '$imports\n$requests\n$models';
      expect(() => formatter.format(fullFile), returnsNormally);
      expect(() => formatter.format(enums), returnsNormally);
    },
  );

  test(
    'end-to-end OpenAPI v3 YAML generation produces valid formattable Dart',
    () {
      const v3Yaml = '''
openapi: 3.0.0
info:
  title: Orders API
  version: "1.0"
paths:
  /orders:
    post:
      operationId: createOrder
      requestBody:
        required: true
        content:
          application/json:
            schema:
              \$ref: '#/components/schemas/Order'
      responses:
        '201':
          description: Created
          content:
            application/json:
              schema:
                \$ref: '#/components/schemas/Order'
components:
  schemas:
    Order:
      type: object
      required:
        - id
      properties:
        id:
          type: string
        createdAt:
          type: string
          format: date-time
''';

      final yamlMap = loadYaml(v3Yaml) as YamlMap;
      final root = SwaggerRoot.fromJson(yamlMap.toMap());
      final allEnums = codeGenerator.generateAllEnums(
        root: root,
        fileName: 'orders',
        options: options,
      );
      final models = codeGenerator.generateModels(
        root,
        'orders',
        options,
        allEnums,
      );
      final requests = codeGenerator.generateRequests(
        root,
        'Orders',
        'orders',
        options,
        allEnums,
      );
      final imports = codeGenerator.generateImportsContent(
        'orders',
        models.contains('@JsonSerializable'),
        options.buildOnlyModels,
        false,
        options.separateModels,
        options,
      );

      final fullFile = '$imports\n$requests\n$models';
      expect(() => formatter.format(fullFile), returnsNormally);
      expect(fullFile, contains('class Order'));
      expect(
        fullFile,
        contains('Future<chopper.Response<Order>> requestOrders'),
      );
    },
  );
}
