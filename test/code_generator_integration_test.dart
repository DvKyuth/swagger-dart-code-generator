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

      final customConverter = codeGenerator.generateCustomJsonConverter(
        'pet_store',
        options,
      );
      final dateToJson = codeGenerator.generateDateToJson(options);
      final indexes = codeGenerator.generateIndexes([
        'pet_store.json',
      ], options);
      final mappings = codeGenerator.generateConverterMappings(true, options);

      final fullFile =
          '$imports\n$requests\n$models\n$customConverter\n$dateToJson';
      expect(() => formatter.format(fullFile), returnsNormally);
      expect(() => formatter.format(enums), returnsNormally);
      expect(() => formatter.format(indexes), returnsNormally);
      expect(() => formatter.format(mappings), returnsNormally);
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

  test('separateModels=true produces formattable service and models files', () {
    const v3Yaml = '''
openapi: 3.0.0
servers:
  - url: https://api.example.com/v1
paths:
  /users:
    get:
      responses:
        '200':
          description: OK
          content:
            application/json:
              schema:
                \$ref: '#/components/schemas/User'
components:
  schemas:
    User:
      type: object
      properties:
        id:
          type: string
        metadata:
          type: object
          additionalProperties:
            type: string
''';
    final separateOptions = GeneratorOptions(
      inputFolder: 'lib/swaggers',
      outputFolder: 'lib/generated',
      separateModels: true,
    );
    final yamlMap = loadYaml(v3Yaml) as YamlMap;
    final root = SwaggerRoot.fromJson(yamlMap.toMap());
    final allEnums = codeGenerator.generateAllEnums(
      root: root,
      fileName: 'users',
      options: separateOptions,
    );
    final models = codeGenerator.generateModels(
      root,
      'users',
      separateOptions,
      allEnums,
    );
    final requests = codeGenerator.generateRequests(
      root,
      'Users',
      'users',
      separateOptions,
      allEnums,
    );
    final imports = codeGenerator.generateImportsContent(
      'users',
      models.contains('@JsonSerializable'),
      separateOptions.buildOnlyModels,
      false,
      separateOptions.separateModels,
      separateOptions,
      hasModelsFile: models.trim().isNotEmpty,
    );
    final converter = codeGenerator.generateCustomJsonConverter(
      'users',
      separateOptions,
    );
    final dateToJson = codeGenerator.generateDateToJson(separateOptions);

    expect(
      () => formatter.format('$imports\n$requests\n$converter'),
      returnsNormally,
    );
    expect(() => formatter.format('$models\n$dateToJson'), returnsNormally);
    expect(requests, contains("Uri.parse('https://api.example.com/v1')"));
    expect(models, contains('final Map<String, String>? metadata;'));
  });

  test(
    'emits dart:convert and dart:typed_data when jsonEncode or Uint8List is used even with overrideToString false',
    () {
      const uploadYaml = '''
openapi: 3.0.3
info:
  title: Upload API
  version: 1.0.0
components:
  schemas:
    Meta:
      type: object
      properties:
        name:
          type: string
paths:
  /upload:
    post:
      requestBody:
        content:
          multipart/form-data:
            schema:
              type: object
              required:
                - meta
                - file
              properties:
                meta:
                  \$ref: '#/components/schemas/Meta'
                file:
                  type: string
                  format: binary
            encoding:
              meta:
                contentType: application/json
      responses:
        '200':
          description: OK
  /raw:
    post:
      requestBody:
        required: true
        content:
          application/octet-stream:
            schema:
              type: string
              format: binary
      responses:
        '200':
          description: OK
''';
      final uploadOptions = GeneratorOptions(
        inputFolder: 'lib/swaggers',
        outputFolder: 'lib/generated',
        overrideToString: false,
        binaryFileType: 'Uint8List',
      );
      final yamlMap = loadYaml(uploadYaml) as YamlMap;
      final root = SwaggerRoot.fromJson(yamlMap.toMap());
      final allEnums = codeGenerator.generateAllEnums(
        root: root,
        fileName: 'upload',
        options: uploadOptions,
      );
      final models = codeGenerator.generateModels(
        root,
        'upload',
        uploadOptions,
        allEnums,
      );
      final requests = codeGenerator.generateRequests(
        root,
        'Upload',
        'upload',
        uploadOptions,
        allEnums,
      );
      final imports = codeGenerator.generateImportsContent(
        'upload',
        models.contains('@JsonSerializable'),
        uploadOptions.buildOnlyModels,
        false,
        uploadOptions.separateModels,
        uploadOptions,
        hasModelsFile: models.trim().isNotEmpty,
        needsJsonEncode: requests.contains('jsonEncode('),
        needsTypedData: requests.contains('Uint8List'),
      );
      final converter = codeGenerator.generateCustomJsonConverter(
        'upload',
        uploadOptions,
      );
      final dateToJson = codeGenerator.generateDateToJson(uploadOptions);

      expect(imports, contains("import 'dart:convert';"));
      expect(imports, contains("import 'dart:typed_data';"));
      expect(
        () => formatter.format(
          '$imports\n$requests\n$models\n$converter\n$dateToJson',
        ),
        returnsNormally,
      );
    },
  );

  test(
    'includePaths prunes unused models and enums end-to-end while keeping formattable Dart',
    () {
      const specYaml = '''
openapi: 3.0.3
info:
  title: Prune API
  version: 1.0.0
components:
  parameters:
    UnusedParam:
      name: unused
      in: query
      schema:
        type: string
        enum: [a, b]
  schemas:
    UsedStatus:
      type: string
      enum: [open, closed]
    UsedItem:
      type: object
      properties:
        status:
          \$ref: '#/components/schemas/UsedStatus'
    UnusedStatus:
      type: string
      enum: [dead, gone]
    UnusedItem:
      type: object
      properties:
        status:
          \$ref: '#/components/schemas/UnusedStatus'
paths:
  /items:
    get:
      responses:
        '200':
          description: OK
          content:
            application/json:
              schema:
                \$ref: '#/components/schemas/UsedItem'
  /admin/unused:
    get:
      responses:
        '200':
          description: OK
          content:
            application/json:
              schema:
                \$ref: '#/components/schemas/UnusedItem'
''';
      final pruneOptions = GeneratorOptions(
        inputFolder: 'lib/swaggers',
        outputFolder: 'lib/generated',
        includePaths: [r'^/items$'],
      );
      final yamlMap = loadYaml(specYaml) as YamlMap;
      final root = SwaggerRoot.fromJson(yamlMap.toMap());
      final allEnums = codeGenerator.generateAllEnums(
        root: root,
        fileName: 'prune',
        options: pruneOptions,
      );
      final enumsCode = codeGenerator.generateEnums(
        root,
        'prune',
        allEnums,
        pruneOptions,
      );
      final models = codeGenerator.generateModels(
        root,
        'prune',
        pruneOptions,
        allEnums,
      );
      final requests = codeGenerator.generateRequests(
        root,
        'Prune',
        'prune',
        pruneOptions,
        allEnums,
      );
      final imports = codeGenerator.generateImportsContent(
        'prune',
        models.contains('@JsonSerializable'),
        pruneOptions.buildOnlyModels,
        enumsCode.isNotEmpty,
        pruneOptions.separateModels,
        pruneOptions,
        hasModelsFile: models.trim().isNotEmpty,
      );
      final converter = codeGenerator.generateCustomJsonConverter(
        'prune',
        pruneOptions,
      );
      final dateToJson = codeGenerator.generateDateToJson(pruneOptions);

      expect(models, contains('class UsedItem'));
      expect(models, isNot(contains('UnusedItem')));
      expect(enumsCode, contains('enum UsedStatus'));
      expect(enumsCode, isNot(contains('UnusedStatus')));
      expect(enumsCode, isNot(contains('UnusedParam')));
      expect(requests, contains('getItems'));
      expect(requests, isNot(contains('getAdminUnused')));
      expect(
        () => formatter.format(
          '$imports\n$requests\n$models\n$converter\n$dateToJson',
        ),
        returnsNormally,
      );
      expect(() => formatter.format(enumsCode), returnsNormally);
    },
  );

  test(
    'gateway pipeline deduplicates prefixes, collapses generic wrappers, and splits services cleanly',
    () {
      const gatewayYaml = '''
openapi: 3.0.3
info:
  title: Gateway API
  version: 1.0.0
components:
  schemas:
    ExpressError:
      type: object
      properties:
        message:
          type: string
    DriverError:
      type: object
      properties:
        message:
          type: string
    ExpressCallDto:
      type: object
      properties:
        id:
          type: string
    DriverJobDto:
      type: object
      properties:
        id:
          type: string
    ResponseOfExpressCallDto:
      type: object
      required: [data]
      properties:
        errors:
          type: array
          nullable: true
          items:
            \$ref: '#/components/schemas/ExpressError'
        data:
          \$ref: '#/components/schemas/ExpressCallDto'
    ResponseOfDriverJobDto:
      type: object
      required: [data]
      properties:
        errors:
          type: array
          nullable: true
          items:
            \$ref: '#/components/schemas/DriverError'
        data:
          \$ref: '#/components/schemas/DriverJobDto'
paths:
  /call/active:
    get:
      responses:
        '200':
          description: OK
          content:
            application/json:
              schema:
                \$ref: '#/components/schemas/ResponseOfExpressCallDto'
  /driver/jobs:
    get:
      responses:
        '200':
          description: OK
          content:
            application/json:
              schema:
                \$ref: '#/components/schemas/ResponseOfDriverJobDto'
''';

      final baseOptions = GeneratorOptions(
        inputFolder: 'lib/swaggers',
        outputFolder: 'lib/generated',
        separateModels: true,
        deduplicatePrefixes: ['Express', 'Driver'],
        mergeCompatibleModels: true,
        genericWrappers: const [
          GenericWrapperConfig(
            name: 'ResponseOf',
            pattern: r'^ResponseOf(.+)$',
            genericField: 'data',
          ),
        ],
      );

      final yamlMap = loadYaml(gatewayYaml) as YamlMap;
      final rawRoot = SwaggerRoot.fromJson(yamlMap.toMap());
      final norm = codeGenerator.normalizeRoot(rawRoot, baseOptions);
      final root = norm.root;
      final allEnums = codeGenerator.generateAllEnums(
        root: root,
        fileName: 'gateway',
        options: baseOptions,
      );
      final wrappers = codeGenerator.analyzeWrappers(
        root: root,
        options: baseOptions,
        allEnums: allEnums,
      );
      final models = codeGenerator.generateModels(
        root,
        'gateway',
        baseOptions,
        allEnums,
        genericWrappers: wrappers,
      );

      final callOptions = baseOptions.copyWith(includePaths: [r'^/call/']);
      final callRequests = codeGenerator.generateRequests(
        root,
        'CallService',
        'call_service',
        callOptions,
        allEnums,
        genericWrappers: wrappers,
      );
      final callImports = codeGenerator.generateImportsContent(
        'call_service',
        models.contains('@JsonSerializable'),
        false,
        false,
        true,
        callOptions,
        hasModelsFile: true,
        modelsFileName: 'gateway',
        enumsFileName: 'gateway',
      );
      final callConverter = codeGenerator.generateCustomJsonConverter(
        'call_service',
        callOptions,
      );

      expect(models, contains('class Error'));
      expect(models, isNot(contains('ExpressError')));
      expect(models, isNot(contains('DriverError')));
      expect(models, contains('class ResponseOf<T>'));
      expect(callImports, contains("import 'gateway.models.swagger.dart';"));
      expect(
        callRequests,
        contains('Future<chopper.Response<ResponseOf<ExpressCallDto>>>'),
      );
      expect(callRequests, isNot(contains('ResponseOfExpressCallDto')));
      expect(callRequests, isNot(contains('driverJobsGet')));
      expect(
        () => formatter.format('$callImports\n$callRequests\n$callConverter'),
        returnsNormally,
      );
    },
  );
}
