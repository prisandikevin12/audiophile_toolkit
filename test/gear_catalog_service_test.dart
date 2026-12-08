import 'dart:io';
import 'package:audiophile_toolkit/core/models/gear_models.dart';
import 'package:audiophile_toolkit/core/services/gear_catalog_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this.payload);

  final String payload;
  int loadCount = 0;

  @override
  Future<ByteData> load(String key) async {
    throw UnimplementedError();
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    loadCount++;
    return payload;
  }
}

void main() {
  test(
    'loads catalog via AssetBundle with caching and supports forceReload',
    () async {
      final raw = await File('assets/data/gear_catalog.json').readAsString();
      final bundle = _FakeAssetBundle(raw);
      final service = GearCatalogService(assetBundle: bundle);

      final first = await service.loadBuiltInCatalog();
      final second = await service.loadBuiltInCatalog();
      expect(bundle.loadCount, 1);
      expect(identical(first, second), isTrue);

      final reloaded = await service.loadBuiltInCatalog(forceReload: true);
      expect(bundle.loadCount, 2);
      expect(reloaded.length, first.length);
    },
  );

  test(
    'filters by query, category, formFactor, connector, termination, and tuning',
    () async {
      final items = GearCatalogService.parseCatalogJson(
        await File('assets/data/gear_catalog.json').readAsString(),
      );
      final service = GearCatalogService();

      final kiwiIems = service.filterItems(
        items,
        const GearSearchFilter(
          category: GearCategory.transducer,
          formFactor: TransducerFormFactor.iem,
          brand: 'Kiwi Ears',
        ),
      );
      expect(
        kiwiIems.map((e) => e.model),
        containsAll(['Cadenza', 'Quartet', 'Orchestra Lite', 'KE4']),
      );

      final qdcGear = service.filterItems(
        items,
        const GearSearchFilter(connector: TransducerConnector.qdc),
      );
      expect(qdcGear.any((e) => e.brand == 'KZ'), isTrue);
      expect(qdcGear.any((e) => e.category == GearCategory.cable), isTrue);

      final bal44Dacs = service.filterItems(
        items,
        const GearSearchFilter(
          category: GearCategory.dacAmp,
          termination: SourceTermination.bal44,
        ),
      );
      expect(
        bal44Dacs.map((e) => e.model),
        containsAll(['RU7', 'KA17', 'Sonata BHD Pro']),
      );

      final planarHp = service.filterItems(
        items,
        const GearSearchFilter(
          query: 'hifiman',
          archetype: GearArchetype.planarHeadphone,
        ),
      );
      expect(
        planarHp.map((e) => e.model),
        containsAll(['HE400se', 'Edition XS']),
      );

      final dacBrands = service.listBrands(
        items,
        category: GearCategory.dacAmp,
      );
      expect(dacBrands, containsAll(['Apple', 'Cayin', 'FiiO', 'Topping']));
    },
  );

  test(
    'mergeWithLocker replaces overridden catalogOriginId and puts custom gear first',
    () async {
      final builtIn = GearCatalogService.parseCatalogJson(
        await File('assets/data/gear_catalog.json').readAsString(),
      );
      final service = GearCatalogService();

      final originalHexa = builtIn.firstWhere(
        (e) => e.id == 'iem_truthear_hexa',
      );
      final modifiedHexa = originalHexa.copyWith(
        id: 'custom_hexa_eq',
        model: 'Hexa (Unit Pribadi)',
        catalogOriginId: originalHexa.id,
        isCustom: true,
      );
      const brandNewCustom = GearItem(
        id: 'custom_boutique_1',
        category: GearCategory.transducer,
        brand: 'IndieAudio',
        model: 'Custom DD',
        archetype: GearArchetype.singleDdIem,
        isCustom: true,
      );

      final merged = service.mergeWithLocker(
        builtIn: builtIn,
        customItems: [modifiedHexa, brandNewCustom],
      );

      expect(merged.any((e) => e.id == 'iem_truthear_hexa'), isFalse);
      expect(merged.any((e) => e.id == 'custom_hexa_eq'), isTrue);
      expect(merged.length, builtIn.length + 1);

      final filtered = service.filterItems(merged, const GearSearchFilter());
      expect(filtered.first.isCustom, isTrue);
      expect(filtered[1].isCustom, isTrue);
    },
  );
}
