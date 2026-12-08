import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/gear_models.dart';

class GearSearchFilter {
  const GearSearchFilter({
    this.query = '',
    this.category,
    this.formFactor,
    this.brand,
    this.connector,
    this.termination,
    this.archetype,
    this.tuningProfile,
    this.tuningTag,
    this.customOnly = false,
  });

  final String query;
  final GearCategory? category;
  final TransducerFormFactor? formFactor;
  final String? brand;
  final TransducerConnector? connector;
  final SourceTermination? termination;
  final GearArchetype? archetype;
  final TuningProfile? tuningProfile;
  final String? tuningTag;
  final bool customOnly;
}

class GearCatalogService {
  static const String defaultAssetPath = 'assets/data/gear_catalog.json';
  static const int currentSchemaVersion = 1;

  GearCatalogService({
    AssetBundle? assetBundle,
    this.assetPath = defaultAssetPath,
  }) : _assetBundle = assetBundle ?? rootBundle;

  final AssetBundle _assetBundle;
  final String assetPath;

  List<GearItem>? _cachedBuiltIn;

  static List<GearItem> parseCatalogJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Root katalog gear bukan objek JSON.');
    }
    final version = decoded['schemaVersion'] as int?;
    if (version == null || version > currentSchemaVersion) {
      throw FormatException('Versi skema katalog tidak didukung: $version');
    }
    final rawItems = decoded['items'];
    if (rawItems is! List<dynamic>) {
      throw const FormatException('Field items pada katalog bukan array.');
    }

    return List<GearItem>.unmodifiable([
      for (final raw in rawItems)
        GearItem.fromJson(raw as Map<String, dynamic>),
    ]);
  }

  Future<List<GearItem>> loadBuiltInCatalog({bool forceReload = false}) async {
    if (!forceReload && _cachedBuiltIn != null) {
      return _cachedBuiltIn!;
    }
    final raw = await _assetBundle.loadString(assetPath);
    final parsed = parseCatalogJson(raw);
    _cachedBuiltIn = parsed;
    return parsed;
  }

  List<GearItem> mergeWithLocker({
    required List<GearItem> builtIn,
    required List<GearItem> customItems,
  }) {
    final overriddenBuiltInIds = <String>{
      for (final custom in customItems) ...[
        custom.id,
        if (custom.catalogOriginId != null &&
            custom.catalogOriginId!.trim().isNotEmpty)
          custom.catalogOriginId!,
      ],
    };

    final merged = <GearItem>[
      for (final custom in customItems) custom.copyWith(isCustom: true),
      for (final item in builtIn)
        if (!overriddenBuiltInIds.contains(item.id)) item,
    ];
    return List<GearItem>.unmodifiable(merged);
  }

  List<GearItem> filterItems(List<GearItem> items, GearSearchFilter filter) {
    final normalizedQuery = filter.query.trim().toLowerCase();
    final normalizedBrand = filter.brand?.trim().toLowerCase();
    final normalizedTag = filter.tuningTag?.trim().toLowerCase();

    final matches = items.where((item) {
      if (filter.customOnly && !item.isCustom) return false;
      if (filter.category != null && item.category != filter.category) {
        return false;
      }
      if (filter.formFactor != null &&
          item.transducerSpecs?.formFactor != filter.formFactor) {
        return false;
      }
      if (normalizedBrand != null &&
          normalizedBrand.isNotEmpty &&
          item.brand.trim().toLowerCase() != normalizedBrand) {
        return false;
      }
      if (filter.archetype != null && item.archetype != filter.archetype) {
        return false;
      }
      if (filter.connector != null) {
        final tConn = item.transducerSpecs?.connector;
        final cConn = item.cableSpecs?.transducerConnector;
        if (tConn != filter.connector && cConn != filter.connector) {
          return false;
        }
      }
      if (filter.termination != null) {
        final dacPorts = item.dacAmpSpecs?.outputs ?? const [];
        final cablePlugs = item.cableSpecs?.allSupportedPlugs ?? const [];
        final hasInDac = dacPorts.any(
          (o) => o.termination == filter.termination,
        );
        final hasInCable = cablePlugs.contains(filter.termination);
        if (!hasInDac && !hasInCable) return false;
      }
      if (filter.tuningProfile != null &&
          item.transducerSpecs?.tuningProfile != filter.tuningProfile) {
        return false;
      }
      if (normalizedTag != null && normalizedTag.isNotEmpty) {
        final tags = item.transducerSpecs?.tuningTags ?? const [];
        final hasTag = tags.any((t) => t.toLowerCase() == normalizedTag);
        if (!hasTag) return false;
      }
      if (normalizedQuery.isNotEmpty && !_matchesQuery(item, normalizedQuery)) {
        return false;
      }
      return true;
    }).toList();

    matches.sort((a, b) {
      if (a.isCustom != b.isCustom) return a.isCustom ? -1 : 1;
      final brandCmp = a.brand.toLowerCase().compareTo(b.brand.toLowerCase());
      if (brandCmp != 0) return brandCmp;
      return a.model.toLowerCase().compareTo(b.model.toLowerCase());
    });

    return List<GearItem>.unmodifiable(matches);
  }

  bool _matchesQuery(GearItem item, String query) {
    final fields = <String?>[
      item.brand,
      item.model,
      item.displayName,
      item.notes,
      item.archetype?.label,
      item.transducerSpecs?.driverConfig,
      item.transducerSpecs?.connector.label,
      item.transducerSpecs?.tuningProfile?.label,
      ...(item.transducerSpecs?.tuningTags ?? const []),
      ...(item.cableSpecs?.ergonomics ?? const []),
      item.eartipFilterSpecs?.acousticTendency.label,
    ];

    final tokens = query.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final haystack = fields
        .whereType<String>()
        .map((s) => s.toLowerCase())
        .join(' ');
    for (final token in tokens) {
      if (!haystack.contains(token)) return false;
    }
    return true;
  }

  List<String> listBrands(List<GearItem> items, {GearCategory? category}) {
    final set = <String>{};
    for (final item in items) {
      if (category != null && item.category != category) continue;
      final brand = item.brand.trim();
      if (brand.isNotEmpty) set.add(brand);
    }
    final sorted = set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return List<String>.unmodifiable(sorted);
  }
}
