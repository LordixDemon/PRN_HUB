import 'models.dart';

/// An immutable snapshot shared by browse, category, search, and tag pages.
class CatalogFilters {
  static const _unset = Object();

  static final RegExp tagDelimiterPattern = RegExp(r'[,;\n]+|\s+(?=#)');
  static final RegExp _leadingHashes = RegExp(r'^#+\s*');
  static final RegExp _innerSpaces = RegExp(r'\s+');

  CatalogFilters({
    Iterable<String> tags = const [],
    String? category,
    this.order = CatalogOrder.featured,
    this.period,
    this.production = CatalogProduction.all,
    this.duration = CatalogDuration.any,
    this.hdOnly = false,
    String? excludedCategory,
  }) : tags = List.unmodifiable(normalizeTags(tags)),
       category = _cleanCategory(category),
       excludedCategory = _cleanCategory(excludedCategory);

  final List<String> tags;
  final String? category;
  final CatalogOrder order;
  final CatalogPeriod? period;
  final CatalogProduction production;
  final CatalogDuration duration;
  final bool hdOnly;
  final String? excludedCategory;

  bool get hasAdvancedFilters =>
      production != CatalogProduction.all ||
      duration != CatalogDuration.any ||
      hdOnly ||
      excludedCategory != null;

  bool get hasExplicitPeriod => period != null && order.supportsPeriod;

  int get activeExtraFilterCount =>
      (hasExplicitPeriod ? 1 : 0) +
      (production != CatalogProduction.all ? 1 : 0) +
      (duration != CatalogDuration.any ? 1 : 0) +
      (hdOnly ? 1 : 0) +
      (excludedCategory != null ? 1 : 0);

  bool get isEmpty => tags.isEmpty && category == null && !hasAdvancedFilters;

  int? get minDuration => duration.minMinutes;
  int? get maxDuration => duration.maxMinutes;

  CatalogFilters copyWith({
    Iterable<String>? tags,
    Object? category = _unset,
    CatalogOrder? order,
    Object? period = _unset,
    CatalogProduction? production,
    CatalogDuration? duration,
    bool? hdOnly,
    Object? excludedCategory = _unset,
  }) {
    return CatalogFilters(
      tags: tags ?? this.tags,
      category: identical(category, _unset)
          ? this.category
          : category as String?,
      order: order ?? this.order,
      period: identical(period, _unset)
          ? this.period
          : period as CatalogPeriod?,
      production: production ?? this.production,
      duration: duration ?? this.duration,
      hdOnly: hdOnly ?? this.hdOnly,
      excludedCategory: identical(excludedCategory, _unset)
          ? this.excludedCategory
          : excludedCategory as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CatalogFilters &&
        _stringListsEqual(other.tags, tags) &&
        other.category == category &&
        other.order == order &&
        other.period == period &&
        other.production == production &&
        other.duration == duration &&
        other.hdOnly == hdOnly &&
        other.excludedCategory == excludedCategory;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(tags),
    category,
    order,
    period,
    production,
    duration,
    hdOnly,
    excludedCategory,
  );

  static String? _cleanCategory(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static String normalizeTag(String raw) => raw
      .trim()
      .replaceFirst(_leadingHashes, '')
      .replaceAll(_innerSpaces, ' ')
      .trim();

  static List<String> normalizeTags(Iterable<String> raw) {
    final seen = <String>{};
    final tags = <String>[];
    for (final item in raw) {
      final tag = normalizeTag(item);
      if (tag.isNotEmpty && seen.add(tag.toLowerCase())) tags.add(tag);
    }
    return tags;
  }

  /// Spaces inside a tag are significant; only explicit separators split it.
  static List<String> parseInput(String raw) =>
      normalizeTags(raw.split(tagDelimiterPattern));

  static bool _stringListsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
