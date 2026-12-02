import 'package:swagger_dart_code_generator/src/code_generators/swagger_additions_generator.dart';
import 'package:swagger_dart_code_generator/src/models/generator_options.dart';
import 'package:test/test.dart';

GeneratorOptions _options({
  bool withConverter = true,
  bool separateModels = false,
  bool buildOnlyModels = false,
  bool overrideToString = true,
  List<String> importPaths = const [],
  List<OverridenModelsItem> overridenModels = const [],
  Map<String, CustomScalar> scalars = const {},
}) => GeneratorOptions(
  inputFolder: 'lib/swaggers',
  outputFolder: 'lib/generated',
  withConverter: withConverter,
  separateModels: separateModels,
  buildOnlyModels: buildOnlyModels,
  overrideToString: overrideToString,
  importPaths: importPaths,
  overridenModels: overridenModels,
  scalars: scalars,
);

void main() {
  group('SwaggerAdditionsGenerator', () {
    test(
      'generateIndexes handles .json, .yaml, .yml, .swagger and deduplicates sorted exports',
      () {
        final generator = SwaggerAdditionsGenerator(_options());
        final output = generator.generateIndexes([
          'lib/swaggers/users-api.yml',
          'lib/swaggers/pets.swagger',
          'lib/swaggers/orders.yaml',
          'lib/swaggers/auth.json',
          'https://example.com/auth.json',
        ]);

        expect(
          output,
          equals(
            "export 'auth.swagger.dart' show Auth;\n"
            "export 'orders.swagger.dart' show Orders;\n"
            "export 'pets.swagger.dart' show Pets;\n"
            "export 'users_api.swagger.dart' show UsersApi;",
          ),
        );
      },
    );

    test(
      'generateImportsContent omits client_mapping when withConverter=false',
      () {
        final generator = SwaggerAdditionsGenerator(
          _options(withConverter: false),
        );
        final output = generator.generateImportsContent(
          'pet_store',
          true,
          false,
          false,
          false,
        );

        expect(output, isNot(contains("import 'client_mapping.dart';")));
        expect(output, contains("part 'pet_store.swagger.chopper.dart';"));
        expect(output, contains("part 'pet_store.swagger.g.dart';"));
      },
    );

    test(
      'generateImportsContent links separateModels when hasModelsFile is true even without @JsonSerializable',
      () {
        final generator = SwaggerAdditionsGenerator(
          _options(separateModels: true),
        );
        final output = generator.generateImportsContent(
          'pet_store',
          false,
          false,
          false,
          true,
          hasModelsFile: true,
        );

        expect(output, contains("import 'pet_store.models.swagger.dart';"));
        expect(output, contains("export 'pet_store.models.swagger.dart';"));
        expect(output, isNot(contains("part 'pet_store.swagger.g.dart';")));
      },
    );

    test(
      'generateImportsContent emits all matching overridenModels, scalars alias, importPaths, and respects overrideToString=false',
      () {
        final generator = SwaggerAdditionsGenerator(
          _options(
            overrideToString: false,
            importPaths: ['package:uuid/uuid.dart'],
            scalars: {
              'uuid': CustomScalar(type: 'Uuid', deserialize: 'Uuid.parse'),
            },
            overridenModels: [
              OverridenModelsItem(
                fileName: 'api',
                overridenModels: ['User'],
                importUrl: '../user.dart',
              ),
              OverridenModelsItem(
                fileName: 'api',
                overridenModels: ['Order'],
                importUrl: '../order.dart',
              ),
              OverridenModelsItem(
                fileName: 'other',
                overridenModels: ['Ignored'],
                importUrl: '../ignored.dart',
              ),
            ],
          ),
        );
        final output = generator.generateImportsContent(
          'api',
          true,
          false,
          true,
          false,
        );

        expect(
          output,
          contains(
            "import 'package:json_annotation/json_annotation.dart' as json;",
          ),
        );
        expect(output, isNot(contains("import 'dart:convert';")));
        expect(output, contains("import '../user.dart';"));
        expect(output, contains("import '../order.dart';"));
        expect(output, isNot(contains("import '../ignored.dart';")));
        expect(output, contains("import 'package:uuid/uuid.dart';"));
      },
    );

    test(
      'generateDateToJson pads year to 4 digits and month/day to 2 digits',
      () {
        final generator = SwaggerAdditionsGenerator(_options());
        final output = generator.generateDateToJson();

        expect(output, contains("date.year.toString().padLeft(4, '0')"));
        expect(output, contains("date.month.toString().padLeft(2, '0')"));
        expect(output, contains("date.day.toString().padLeft(2, '0')"));
        expect(output, contains('class Wrapped<T>'));
      },
    );

    test(
      'generateCustomJsonConverter handles DateTime, double, String bodyString, and withConverter=false',
      () {
        final enabled = SwaggerAdditionsGenerator(
          _options(),
        ).generateCustomJsonConverter('api');
        expect(enabled, contains('if (T == DateTime && entity is String)'));
        expect(enabled, contains('if (T == double && entity is num)'));
        expect(enabled, contains('body: response.bodyString as ResultType'));
        expect(enabled, contains("response.bodyString.replaceAll('\"', '')"));

        final disabled = SwaggerAdditionsGenerator(
          _options(withConverter: false),
        ).generateCustomJsonConverter('api');
        expect(disabled, isEmpty);
      },
    );
  });
}
