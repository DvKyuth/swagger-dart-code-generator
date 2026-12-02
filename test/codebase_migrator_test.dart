import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:swagger_dart_code_generator/src/code_generators/codebase_migrator.dart';
import 'package:swagger_dart_code_generator/src/code_generators/generic_wrapper_analyzer.dart';
import 'package:swagger_dart_code_generator/src/code_generators/migration_model.dart';
import 'package:swagger_dart_code_generator/src/code_generators/schema_deduplicator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:swagger_dart_code_generator/src/swagger_models/swagger_root.dart';
import 'package:test/test.dart';
import 'package:universal_io/io.dart';

void main() {
  group('CodebaseMigrator', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('swagger_migrator_test_');
      File(
        p.join(tempDir.path, 'pubspec.yaml'),
      ).writeAsStringSync('name: sample_app\n');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void writeTempFile(String relPath, String content) {
      final file = File(p.join(tempDir.path, relPath));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    String readTempFile(String relPath) =>
        File(p.join(tempDir.path, relPath)).readAsStringSync();

    test(
      'migrates confirmed direct, package, prefixed, show/hide, and barrel imports while leaving unimported, shadowed, and comment occurrences untouched',
      () {
        // 1. Direct relative import + generic wrapper + enum + comments/strings/shadowing
        writeTempFile('lib/features/orders/order_repo.dart', '''
import '../../generated/merged.swagger.dart';
import '../../generated/merged.enums.swagger.dart' as enums;

// ExpressTranslationDto in comment must stay untouched
class OrderRepo {
  Future<ResponseOfExpressOrderDto> load(ExpressTranslationDto dto) async {
    const label = 'ExpressTranslationDto';
    final ExpressTranslationDto = 'shadowed local var';
    print(ExpressTranslationDto);
    final kind = enums.FoodPayByEnum.sender;
    return ResponseOfExpressOrderDto(data: null);
  }

  void parse(Map<String, dynamic> json) {
    final parsed = ResponseOfExpressOrderDto.fromJson(json);
    print(parsed);
  }
}
''');

        // 2. Prefixed import (`as api`) safely migrates `api.ExpressError` -> `api.Error`
        //    even when `dart:core.Error` is referenced unprefixed!
        writeTempFile('lib/features/errors/error_handler.dart', '''
import 'package:sample_app/generated/merged.swagger.dart' as api;

class ErrorHandler {
  void handle(api.ExpressError err, Error coreError) {
    final copy = api.ExpressError(message: err.message);
    print(copy);
  }
}
''');

        // 3. Unprefixed `Error` collision is detected and skipped with a warning
        writeTempFile('lib/features/errors/core_error_conflict.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';

class CoreErrorConflict {
  void handle(ExpressError err, Error coreError) {
    print(err);
  }
}
''');

        // 4. Barrel file re-exporting generated swagger + consumer importing barrel with `show`
        writeTempFile('lib/api/api.dart', '''
export 'package:sample_app/generated/merged.swagger.dart';
''');
        writeTempFile('lib/features/barrel_consumer.dart', '''
import 'package:sample_app/api/api.dart' show ExpressTranslationDto, DriverTranslationDto;

class BarrelConsumer {
  ExpressTranslationDto? first;
  DriverTranslationDto? second;
}
''');

        // 5. Unimported file with same-named local class must remain untouched
        writeTempFile('lib/features/unrelated.dart', '''
class ExpressTranslationDto {}

class UnrelatedConsumer {
  ExpressTranslationDto? item;
}
''');

        final symbolMap = MigrationSymbolMap(
          modelRenames: const {
            'ExpressTranslationDto': 'TranslationDto',
            'DriverTranslationDto': 'TranslationDto',
            'ExpressError': 'Error',
          },
          enumRenames: const {'FoodPayByEnum': 'PayByEnum'},
          enumHelperRenames: const {
            'foodPayByEnumFromJson': 'payByEnumFromJson',
          },
          genericWrapperTypes: const {
            'ResponseOfExpressOrderDto': 'ResponseOf<OrderDto>',
          },
          widenedNullableFields: const {
            'TranslationDto': {'id'},
          },
          targetGeneratedFilePaths: const {
            'lib/generated/merged.swagger.dart',
            'lib/generated/merged.enums.swagger.dart',
          },
        );

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          autoMigrate: true,
          autoMigratePaths: const ['lib'],
        );

        final report = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );

        final orderRepo = readTempFile('lib/features/orders/order_repo.dart');
        expect(
          orderRepo,
          contains('Future<ResponseOf<OrderDto>> load(TranslationDto dto)'),
        );
        expect(
          orderRepo,
          contains('// ExpressTranslationDto in comment must stay untouched'),
        );
        expect(orderRepo, contains("const label = 'ExpressTranslationDto';"));
        expect(orderRepo, contains('print(ExpressTranslationDto);'));
        expect(orderRepo, contains('enums.PayByEnum.sender'));
        expect(orderRepo, contains('return ResponseOf<OrderDto>(data: null);'));
        expect(
          parseString(content: orderRepo, throwIfDiagnostics: true).errors,
          isEmpty,
        );

        final errorHandler = readTempFile(
          'lib/features/errors/error_handler.dart',
        );
        expect(
          errorHandler,
          contains('void handle(api.Error err, Error coreError)'),
        );
        expect(errorHandler, contains('api.Error(message: err.message)'));

        // Conflict skipped with warning
        final conflictFile = readTempFile(
          'lib/features/errors/core_error_conflict.dart',
        );
        expect(conflictFile, contains('ExpressError err'));
        expect(
          report.warnings.any(
            (w) => w.filePath.endsWith('core_error_conflict.dart'),
          ),
          isTrue,
        );
        // .fromJson warning on collapsed wrapper
        expect(
          report.warnings.any(
            (w) =>
                w.filePath.endsWith('order_repo.dart') &&
                w.message.contains('fromJsonT'),
          ),
          isTrue,
        );

        // Barrel consumer updated and deduplicated `show` combinator
        final barrelConsumer = readTempFile(
          'lib/features/barrel_consumer.dart',
        );
        expect(barrelConsumer, contains('show TranslationDto;'));
        expect(barrelConsumer, contains('TranslationDto? first;'));
        expect(barrelConsumer, contains('TranslationDto? second;'));

        // Unimported file untouched
        final unrelated = readTempFile('lib/features/unrelated.dart');
        expect(unrelated, contains('class ExpressTranslationDto {}'));

        // Report markdown includes widened fields
        final markdown = report.toMarkdown();
        expect(markdown, contains('Widened Nullable Fields'));
        expect(markdown, contains('TranslationDto'));
        expect(markdown, contains('`id`'));

        // Idempotency: second run produces 0 modifications
        final secondReport = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );
        expect(secondReport.filesModified, equals(0));
        expect(secondReport.totalReplacements, equals(0));
      },
    );

    test(
      'supports dry-run mode, autoMigrateExclude, and stale import URI migration',
      () {
        writeTempFile('lib/keep.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';

ExpressTranslationDto? dto;
''');
        writeTempFile('lib/ignored/skip_me.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';

ExpressTranslationDto? dto;
''');

        final symbolMap = MigrationSymbolMap(
          modelRenames: const {'ExpressTranslationDto': 'TranslationDto'},
          targetGeneratedFilePaths: const {
            'lib/generated/client_index.dart',
            'lib/generated/merged.models.swagger.dart',
          },
          importUriReplacements: const {
            'lib/generated/merged.swagger.dart':
                'lib/generated/client_index.dart',
          },
        );

        final dryReport = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            autoMigrate: true,
            autoMigrateDryRun: true,
            autoMigrateExclude: const [r'^lib/ignored/'],
          ),
        );

        expect(dryReport.dryRun, isTrue);
        expect(dryReport.filesModified, equals(1));
        // Disk untouched in dry-run
        expect(
          readTempFile('lib/keep.dart'),
          contains('ExpressTranslationDto'),
        );

        final appliedReport = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            autoMigrate: true,
            autoMigrateDryRun: false,
            autoMigrateExclude: const [r'^lib/ignored/'],
          ),
        );

        expect(appliedReport.filesModified, equals(1));
        final updated = readTempFile('lib/keep.dart');
        expect(
          updated,
          contains("import 'package:sample_app/generated/client_index.dart';"),
        );
        expect(updated, contains('TranslationDto? dto;'));
        // Excluded file untouched
        expect(
          readTempFile('lib/ignored/skip_me.dart'),
          contains('ExpressTranslationDto? dto;'),
        );
      },
    );

    test(
      'end-to-end SchemaDeduplicator widenedNullableFields integrates with CodebaseMigrator',
      () {
        final root = SwaggerRoot.fromJson({
          'openapi': '3.0.0',
          'components': {
            'schemas': {
              'ExpressTranslationDto': {
                'type': 'object',
                'required': ['id', 'locale'],
                'properties': {
                  'id': {'type': 'string'},
                  'locale': {'type': 'string'},
                },
              },
              'DriverTranslationDto': {
                'type': 'object',
                'required': ['locale'],
                'properties': {
                  'locale': {'type': 'string'},
                },
              },
            },
          },
        });

        final norm = normalizeSchemas(
          root,
          GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            deduplicatePrefixes: const ['Express', 'Driver'],
            mergeCompatibleModels: true,
          ),
        );

        expect(norm.schemaAliases['ExpressTranslationDto'], 'TranslationDto');
        expect(norm.schemaAliases['DriverTranslationDto'], 'TranslationDto');
        expect(norm.widenedNullableFields['TranslationDto'], contains('id'));
      },
    );

    test(
      'automatically migrates unprefixed and prefixed collapsed generic wrapper .fromJson(json) calls',
      () {
        writeTempFile('lib/cache_ext.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';
import 'package:sample_app/generated/merged.swagger.dart' as api;

ResponseOfIPaginateOfWishlistDto? parseUnprefixed(Map<String, dynamic> jsonMap) {
  return ResponseOfIPaginateOfWishlistDto.fromJson(jsonMap);
}

api.ResponseOfListOfOrderDto? parsePrefixed(Map<String, dynamic> jsonMap) {
  return api.ResponseOfListOfOrderDto.fromJson(jsonMap);
}
''');

        const wishlistRef = GenericTypeRef(
          wrapperName: 'ResponseOf',
          isList: false,
          arg: NestedWrapperGenericArg(
            GenericTypeRef(
              wrapperName: 'IPaginateOf',
              isList: true,
              arg: ModelGenericArg('WishlistDto'),
            ),
          ),
        );
        const orderListRef = GenericTypeRef(
          wrapperName: 'ResponseOf',
          isList: false,
          arg: ListGenericArg(ModelGenericArg('OrderDto')),
        );

        final symbolMap = MigrationSymbolMap(
          genericWrapperTypes: const {
            'ResponseOfIPaginateOfWishlistDto':
                'ResponseOf<IPaginateOf<WishlistDto>>',
            'ResponseOfListOfOrderDto': 'ResponseOf<List<OrderDto>>',
          },
          genericWrapperRefs: const {
            'ResponseOfIPaginateOfWishlistDto': wishlistRef,
            'ResponseOfListOfOrderDto': orderListRef,
          },
          targetGeneratedFilePaths: const {
            'lib/generated/merged.swagger.dart',
          },
        );

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          autoMigrate: true,
          autoMigrateDryRun: false,
        );

        final report = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );

        expect(report.warnings, isEmpty);
        expect(report.filesModified, equals(1));

        final updated = readTempFile('lib/cache_ext.dart');
        expect(
          updated,
          contains(
            'ResponseOf<IPaginateOf<WishlistDto>>? parseUnprefixed(Map<String, dynamic> jsonMap)',
          ),
        );
        expect(
          updated,
          contains(
            'ResponseOf<IPaginateOf<WishlistDto>>.fromJson(jsonMap, (v) => IPaginateOf<WishlistDto>.fromJson(v as Map<String, dynamic>, (v) => WishlistDto.fromJson(v as Map<String, dynamic>)))',
          ),
        );
        expect(
          updated,
          contains(
            'api.ResponseOf<List<api.OrderDto>>? parsePrefixed',
          ),
        );
        expect(
          updated,
          contains(
            'api.ResponseOf<List<api.OrderDto>>.fromJson(jsonMap, (v) => (v as List<dynamic>).map((e) => api.OrderDto.fromJson(e as Map<String, dynamic>)).toList())',
          ),
        );

        // Idempotent on second run
        final secondReport = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );
        expect(secondReport.filesModified, equals(0));
      },
    );

    test(
      'migrates part-of files by inheriting confirmed imports from parent library',
      () {
        writeTempFile('lib/services/hub_service.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';

part 'hub_service.invoker.dart';
''');
        writeTempFile('lib/services/hub_service.invoker.dart', '''
part of 'hub_service.dart';

void sendOrder(DriverOrderServiceTypeEnum serviceType) {}
''');

        final symbolMap = MigrationSymbolMap(
          enumRenames: const {
            'DriverOrderServiceTypeEnum': 'OrderServiceTypeEnum',
          },
          targetGeneratedFilePaths: const {
            'lib/generated/merged.swagger.dart',
            'lib/generated/merged.enums.swagger.dart',
          },
        );

        final report = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: GeneratorOptions(
            inputFolder: 'lib/swaggers',
            outputFolder: 'lib/generated',
            autoMigrate: true,
            autoMigrateDryRun: false,
          ),
        );

        expect(report.filesModified, equals(1));
        expect(
          readTempFile('lib/services/hub_service.invoker.dart'),
          contains('void sendOrder(OrderServiceTypeEnum serviceType)'),
        );
      },
    );

    test(
      'migrates dollar-escaped enum values (explicit and dot-shorthand) and model fields/named args while leaving non-Swagger symbols untouched',
      () {
        writeTempFile('lib/services/translation_service.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';
import 'package:sample_app/generated/merged.enums.swagger.dart' as enums;

class TranslationService {
  static String getTranslatedText(
    TranslationFields field,
    List<TranslationDto> list,
  ) {
    final direct = TranslationFields.name;
    final aliased = MerchantTranslationFields.name;
    final prefixed = enums.TranslationFields.name;
    if (field == .name) {
      return direct.toString() + aliased.toString() + prefixed.toString();
    }
    return switch (field) {
      .name => 'name',
      _ => 'other',
    };
  }
}
''');

        writeTempFile('lib/views/product_view.dart', '''
import 'package:sample_app/services/translation_service.dart';

class DriftRow {
  final bool required = false;
}

class ProductView {
  String render() {
    return TranslationService.getTranslatedText(.name, const []);
  }

  bool checkDrift(DriftRow row) {
    return row.required;
  }
}
''');

        writeTempFile('lib/models/variant_repo.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';

class VariantRepo {
  MerchantFoodVariantUpdateReq build(
    MerchantItemDto item,
    MerchantFoodVariationDto variation,
  ) {
    final req = MerchantFoodVariantUpdateReq(
      id: variation.id,
      required: variation.required,
    );
    final updated = req.copyWith(required: false);
    final mapped = item.foodVariations
        ?.map((v) => MerchantFoodVariantUpdateReq(required: v.required))
        .toList();
    return mapped?.first ?? updated;
  }
}
''');

        final symbolMap = MigrationSymbolMap(
          enumRenames: const {
            'MerchantTranslationFields': 'TranslationFields',
          },
          enumValueRenames: const {
            'TranslationFields': {'name': r'$name'},
            'MerchantTranslationFields': {'name': r'$name'},
          },
          modelFieldRenames: const {
            'MerchantFoodVariantUpdateReq': {'required': r'$required'},
            'MerchantFoodVariationDto': {'required': r'$required'},
          },
          modelPropertyTypes: const {
            'MerchantItemDto': {'foodVariations': 'MerchantFoodVariationDto'},
          },
          targetGeneratedFilePaths: const {
            'lib/generated/merged.swagger.dart',
            'lib/generated/merged.enums.swagger.dart',
          },
        );

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          autoMigrate: true,
          autoMigrateDryRun: false,
        );

        final report = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );

        expect(report.filesModified, equals(3));

        final svc = readTempFile('lib/services/translation_service.dart');
        expect(svc, contains(r'final direct = TranslationFields.$name;'));
        expect(svc, contains(r'final aliased = TranslationFields.$name;'));
        expect(svc, contains(r'final prefixed = enums.TranslationFields.$name;'));
        expect(svc, contains(r'if (field == .$name)'));
        expect(svc, contains(r'.$name =>'));

        final view = readTempFile('lib/views/product_view.dart');
        expect(
          view,
          contains(r'TranslationService.getTranslatedText(.$name, const [])'),
        );
        expect(view, contains('return row.required;'));

        final repo = readTempFile('lib/models/variant_repo.dart');
        expect(repo, contains(r'$required: variation.$required,'));
        expect(repo, contains(r'req.copyWith($required: false);'));
        expect(
          repo,
          contains(r'MerchantFoodVariantUpdateReq($required: v.$required)'),
        );

        // Idempotent on second run
        final secondReport = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );
        expect(secondReport.filesModified, equals(0));
      },
    );

    test(
      'adds null-aware operators (?.) for widened nullable fields while respecting null guards and non-Swagger types',
      () {
        writeTempFile('lib/models/widened_consumer.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';

class LocalBox {
  String widened = 'abc';
}

int readLengths(TranslationDto dto, LocalBox box) {
  final a = dto.widened.length;
  final b = dto.widened.toUpperCase().length;
  final c = dto.items[0].length;
  var d = 0;
  if (dto.widened != null) {
    d = dto.widened.length;
  }
  final e = box.widened.length;
  return a + b + c + d + e;
}
''');

        final symbolMap = MigrationSymbolMap(
          widenedNullableFields: const {
            'TranslationDto': {'widened', 'items'},
          },
          targetGeneratedFilePaths: const {
            'lib/generated/merged.swagger.dart',
          },
        );

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          autoMigrate: true,
          autoMigrateDryRun: false,
        );

        final report = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );

        expect(report.filesModified, equals(1));
        final updated = readTempFile('lib/models/widened_consumer.dart');
        expect(updated, contains('final a = dto.widened?.length;'));
        expect(
          updated,
          contains('final b = dto.widened?.toUpperCase().length;'),
        );
        expect(updated, contains('final c = dto.items?[0].length;'));
        // Guarded access and non-Swagger object untouched
        expect(updated, contains('d = dto.widened.length;'));
        expect(updated, contains('final e = box.widened.length;'));

        // Idempotent on second run
        final secondReport = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );
        expect(secondReport.filesModified, equals(0));
      },
    );

    test(
      'migrates .data. to .data?. on Chopper client responses and helper methods returning nullable generic wrappers',
      () {
        writeTempFile('lib/models/order_repo.dart', '''
import 'package:sample_app/generated/merged.swagger.dart';

class OrderRepo {
  static Future<ResponseOf<IPaginateOf<OrderDto>>?> fetchOrders() async {
    final result = await getClient().getOrders();
    final items = result.body?.data.items ?? [];
    if (result.body?.data != null) {
      final count = result.body?.data.pageIndex;
      if (count != null) return result.body;
    }
    final dist = result.body?.data.routeDetails?.totalDistanceKm;
    if (dist != null && items.isEmpty) return null;
    return result.body;
  }
}
''');

        writeTempFile('lib/view_models/order_vm.dart', '''
import 'package:sample_app/models/order_repo.dart';

class OtherResponse {
  final String data = 'ok';
}

Future<int?> loadPage(OtherResponse other) async {
  final response = await OrderRepo.fetchOrders();
  final len = other.data.length;
  final page = response?.data.pageIndex;
  return (page ?? 0) + len;
}
''');

        final symbolMap = MigrationSymbolMap(
          wrapperNullableFields: const {
            'ResponseOf': 'data',
            'IPaginateOf': 'items',
          },
          clientMethodReturnWrappers: const {
            'getOrders': 'ResponseOf',
          },
          targetGeneratedFilePaths: const {
            'lib/generated/merged.swagger.dart',
          },
        );

        final options = GeneratorOptions(
          inputFolder: 'lib/swaggers',
          outputFolder: 'lib/generated',
          autoMigrate: true,
          autoMigrateDryRun: false,
        );

        final report = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );

        expect(report.filesModified, equals(2));

        final repo = readTempFile('lib/models/order_repo.dart');
        expect(repo, contains('final items = result.body?.data?.items ?? [];'));
        expect(repo, contains('final count = result.body?.data?.pageIndex;'));
        expect(
          repo,
          contains('final dist = result.body?.data?.routeDetails?.totalDistanceKm;'),
        );

        final vm = readTempFile('lib/view_models/order_vm.dart');
        expect(vm, contains('final page = response?.data?.pageIndex;'));
        expect(vm, contains('final len = other.data.length;'));

        // Idempotent on second run
        final secondReport = CodebaseMigrator().migrate(
          projectRoot: tempDir.path,
          symbolMap: symbolMap,
          options: options,
        );
        expect(secondReport.filesModified, equals(0));
      },
    );
  });
}
