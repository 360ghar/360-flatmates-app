import 'package:flutter/material.dart';

import '../../../../core/domain/wire_enums.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../../discover/domain/property_listing.dart';
import '../../listings_repository.dart';
import '../../../shared/presentation/flatmates_price_text.dart';

/// Inline validation flags surfaced on the current step.
typedef ListingStepValidation = ({
  bool society,
  bool city,
  bool locality,
  bool rent,
  bool deposit,
  bool maintenance,
  bool cost,
  bool electricity,
  bool photos,
  bool floor,
  bool totalFloors,
});

const ListingStepValidation kNoListingValidation = (
  society: false,
  city: false,
  locality: false,
  rent: false,
  deposit: false,
  maintenance: false,
  cost: false,
  electricity: false,
  photos: false,
  floor: false,
  totalFloors: false,
);

/// Computes which inline validation hints to show for [step]. Optional numeric
/// fields are flagged only when present but unparseable; required fields when
/// missing. Pure so it is unit-testable and keeps the page widget small.
ListingStepValidation computeStepValidation(ListingFormData data, int step) {
  bool invalidNumber(String v) => v.isNotEmpty && double.tryParse(v) == null;
  if (step == 0) {
    return (
      society: data.society.isEmpty,
      city: data.city.isEmpty,
      locality: data.locality.isEmpty,
      rent: false,
      deposit: false,
      maintenance: false,
      cost: false,
      electricity: false,
      photos: false,
      floor: false,
      totalFloors: false,
    );
  }
  if (step == 3) {
    return kNoListingValidation.copyWith(photos: data.roomPhotoUrls.length < 2);
  }
  if (step == 4) {
    return kNoListingValidation.copyWith(
      floor: !data.floorIsValid,
      totalFloors: !data.totalFloorsIsValid,
    );
  }
  if (step != 5) return kNoListingValidation;
  final estText = data.electricityEstController.text.trim();
  return (
    society: false,
    city: false,
    locality: false,
    rent: data.rent.isEmpty || double.tryParse(data.rent) == null,
    deposit: invalidNumber(data.deposit),
    maintenance: invalidNumber(data.maintenance),
    cost:
        invalidNumber(data.cookCostController.text.trim()) ||
        invalidNumber(data.maidCostController.text.trim()) ||
        invalidNumber(data.setupCostController.text.trim()) ||
        invalidNumber(data.otherChargesController.text.trim()),
    electricity:
        data.electricityIncluded == 'separate' &&
        (estText.isEmpty || double.tryParse(estText) == null),
    photos: false,
    floor: false,
    totalFloors: false,
  );
}

extension on ListingStepValidation {
  ListingStepValidation copyWith({
    bool? photos,
    bool? floor,
    bool? totalFloors,
  }) => (
    society: society,
    city: city,
    locality: locality,
    rent: rent,
    deposit: deposit,
    maintenance: maintenance,
    cost: cost,
    electricity: electricity,
    photos: photos ?? this.photos,
    floor: floor ?? this.floor,
    totalFloors: totalFloors ?? this.totalFloors,
  );
}

/// Scalar (non-controller, non-set) listing fields restored when editing.
typedef ListingEditScalars = ({
  String roomType,
  String societyType,
  String genderPreference,
  String flatConfig,
  String? videoTourUrl,
  DateTime? availableFrom,
  String? kitchenType,
  String? ventilationType,
  String electricityIncluded,

  /// Preferred flatmate age range, or null when the listing has none.
  double? ageMin,
  double? ageMax,

  /// A stored furnishing level the furnishing chips cannot show: `unfurnished`
  /// (the chips are `furnished` and `semi_furnished`). Saving keeps it unless
  /// the owner picks a chip, so an edit does not clear it.
  FurnishingLevel? keptFurnishingLevel,
});

/// Populates [controllers] and the mutable [sets] in place from [listing] for
/// edit mode, returning the remaining scalar fields for the caller to apply.
/// Keeps the listing→form mapping in the data layer (off the page widget).
ListingEditScalars populateListingControllers({
  required PropertyListing listing,
  required TextEditingController society,
  required TextEditingController address,
  required TextEditingController city,
  required TextEditingController locality,
  required TextEditingController rent,
  required TextEditingController deposit,
  required TextEditingController maintenance,
  required TextEditingController typicalDay,
  required TextEditingController floor,
  required TextEditingController totalFloors,
  required TextEditingController electricityEst,
  required TextEditingController cookCost,
  required TextEditingController maidCost,
  required TextEditingController setupCost,
  required TextEditingController otherCharges,
  required TextEditingController otherChargesDescription,
  required TextEditingController windowsCount,
  required TextEditingController ventilationShafts,
  required Set<String> roomFurnishing,
  required Set<String> roomFeatures,
  required Set<String> societyAmenities,
  required Set<String> societyVibeTags,
  required Set<String> nonNegotiables,
  required List<String> roomPhotoUrls,
  required String fallbackRoomType,
  required String fallbackSocietyType,
  required String fallbackGenderPreference,
}) {
  final prefs = listing.preferences ?? const <String, dynamic>{};
  // Society/building name lives in sub_locality, not the composed title.
  society.text = listing.subLocality ?? _stripConfigPrefix(listing.title);
  address.text = _typedStreet(listing);
  city.text = listing.city ?? '';
  locality.text = listing.locality ?? '';
  rent.text = listing.monthlyRent.toStringAsFixed(0);
  deposit.text = listing.securityDeposit?.toStringAsFixed(0) ?? '';
  maintenance.text = listing.maintenanceCharges?.toStringAsFixed(0) ?? '';
  typicalDay.text = listing.description ?? '';
  if (listing.floorNumber != null) floor.text = '${listing.floorNumber}';
  if (listing.totalFloors != null) {
    totalFloors.text = '${listing.totalFloors}';
  }
  if (listing.setupCost != null) {
    setupCost.text = listing.setupCost!.toStringAsFixed(0);
  }
  if (listing.otherCharges != null) {
    otherCharges.text = listing.otherCharges!.toStringAsFixed(0);
  }
  otherChargesDescription.text = listing.otherChargesDescription ?? '';
  if (listing.windowsCount != null) {
    windowsCount.text = '${listing.windowsCount}';
  }
  if (listing.ventilationShafts != null) {
    ventilationShafts.text = '${listing.ventilationShafts}';
  }
  final electricityIncluded = prefs['electricity_included'] as String? ?? '';
  if (prefs['electricity_est'] is num) {
    electricityEst.text = (prefs['electricity_est'] as num)
        .toDouble()
        .toStringAsFixed(0);
  }
  if (prefs['cook_cost'] is num) {
    cookCost.text = (prefs['cook_cost'] as num).toDouble().toStringAsFixed(0);
  }
  if (prefs['maid_cost'] is num) {
    maidCost.text = (prefs['maid_cost'] as num).toDouble().toStringAsFixed(0);
  }
  roomFurnishing
    ..clear()
    ..addAll(restoredFurnishingPicks(listing));
  roomFeatures
    ..clear()
    // The furnishing chips own `furnished` and `semi_furnished`: keeping them
    // here too would stay on the listing after the owner unticks the chip.
    ..addAll(
      listing.features.where(
        (f) => f != 'video_tour' && !roomFurnishing.contains(f),
      ),
    );
  societyAmenities
    ..clear()
    ..addAll((prefs['society_amenities'] as List?)?.cast<String>() ?? const []);
  societyVibeTags
    ..clear()
    ..addAll(
      (prefs['society_vibe_tags'] as List?)?.cast<String>() ?? listing.tags,
    );
  roomPhotoUrls
    ..clear()
    ..addAll(listing.imageUrls);
  nonNegotiables
    ..clear()
    ..addAll((prefs['non_negotiables'] as List?)?.cast<String>() ?? const []);
  return (
    roomType: listing.sharingType ?? fallbackRoomType,
    societyType: prefs['society_type'] as String? ?? fallbackSocietyType,
    genderPreference: listing.genderPreference ?? fallbackGenderPreference,
    flatConfig: switch (listing.bedrooms) {
      1 => '1BHK',
      3 => '3BHK',
      final int b when b >= 4 => '4BHK',
      _ => '2BHK',
    },
    videoTourUrl: listing.videoTourUrl,
    availableFrom: listing.availableFrom,
    kitchenType: listing.kitchenType,
    ventilationType: listing.ventilationType,
    electricityIncluded: electricityIncluded.isEmpty
        ? 'separate'
        : electricityIncluded,
    ageMin: _parseAgePreference(prefs['preferred_age_min']),
    ageMax: _parseAgePreference(prefs['preferred_age_max']),
    keptFurnishingLevel:
        listing.furnishingLevel == FurnishingLevel.unfurnished.wire
        ? FurnishingLevel.unfurnished
        : null,
  );
}

/// The furnishing chips (`furnished`, `semi_furnished`) the stored listing says
/// were picked: those in its `features`, plus its `furnishing_level` (the
/// server derives it from the rooms). Without this the form opens with no pick,
/// and saving it sends `furnishing_level: null`, which clears the stored level.
@visibleForTesting
Set<String> restoredFurnishingPicks(PropertyListing listing) => {
  for (final level in const [
    FurnishingLevel.furnished,
    FurnishingLevel.semiFurnished,
  ])
    if (listing.features.contains(level.wire) ||
        listing.furnishingLevel == level.wire)
      level.wire,
};

/// The street the owner typed, from the typed `full_address` field. A stored
/// address equal to the composed society, locality and city is what the form
/// sends when no street was typed, so it reads back as empty.
String _typedStreet(PropertyListing listing) {
  final saved = listing.fullAddress?.trim() ?? '';
  final composed = composeListingAddress(
    subLocality: listing.subLocality,
    locality: listing.locality,
    city: listing.city,
  );
  return saved == composed ? '' : saved;
}

/// Parses one preferred-age preference defensively.
///
/// Preferences are server JSON, so the value can be a number, a numeric
/// string, or absent. Casting to `num` threw on the string form and aborted
/// the whole edit-form load; anything unparseable now means "no preference".
double? _parseAgePreference(Object? value) =>
    double.tryParse(value?.toString() ?? '');

/// Removes a leading "NBHK in " prefix (e.g. "2BHK in ") so editing a listing
/// whose title was composed by the builder does not double up on re-submit.
String _stripConfigPrefix(String title) {
  final match = RegExp(r'^\d+BHK in ').firstMatch(title);
  return match == null ? title : title.substring(match.end);
}

/// Immutable snapshot of all listing form data, passed to step widgets.
class ListingFormData {
  const ListingFormData({
    // Location
    required this.societyController,
    required this.addressController,
    required this.cityController,
    required this.localityController,
    // Society
    required this.societyType,
    required this.societyAmenities,
    required this.societyVibeTags,
    // Room
    required this.roomType,
    required this.roomFurnishing,
    required this.roomFeatures,
    required this.roomPhotoUrls,
    required this.videoTourUrl,
    required this.videoUploading,
    // Flat
    required this.flatConfig,
    required this.floorController,
    required this.totalFloorsController,
    required this.flatAmenities,
    required this.kitchenType,
    required this.ventilationType,
    required this.windowsController,
    required this.ventilationShaftsController,
    // Costs
    required this.rentController,
    required this.depositController,
    required this.maintenanceController,
    required this.electricityIncluded,
    required this.electricityEstController,
    required this.cookCostController,
    required this.maidCostController,
    required this.setupCostController,
    required this.otherChargesController,
    required this.otherChargesDescriptionController,
    // About
    required this.typicalDayController,
    required this.genderPreference,
    required this.ageMin,
    required this.ageMax,
    required this.nonNegotiables,
    required this.availableFrom,
    this.keptFurnishingLevel,
  });

  // Location
  final TextEditingController societyController;
  final TextEditingController addressController;
  final TextEditingController cityController;
  final TextEditingController localityController;
  // Society
  final String societyType;
  final Set<String> societyAmenities;
  final Set<String> societyVibeTags;
  // Room
  final String roomType;
  final Set<String> roomFurnishing;
  final Set<String> roomFeatures;
  final List<String> roomPhotoUrls;
  final String? videoTourUrl;
  final bool videoUploading;
  // Flat
  final String flatConfig;
  final TextEditingController floorController;
  final TextEditingController totalFloorsController;
  final Set<String> flatAmenities;
  final String? kitchenType;
  final String? ventilationType;
  final TextEditingController windowsController;
  final TextEditingController ventilationShaftsController;
  // Costs
  final TextEditingController rentController;
  final TextEditingController depositController;
  final TextEditingController maintenanceController;
  final String electricityIncluded;
  final TextEditingController electricityEstController;
  final TextEditingController cookCostController;
  final TextEditingController maidCostController;
  final TextEditingController setupCostController;
  final TextEditingController otherChargesController;
  final TextEditingController otherChargesDescriptionController;
  // About
  final TextEditingController typicalDayController;
  final String genderPreference;
  final double ageMin;
  final double ageMax;
  final Set<String> nonNegotiables;
  final DateTime? availableFrom;

  /// The stored level the chips cannot show (see [ListingEditScalars]).
  final FurnishingLevel? keptFurnishingLevel;

  /// Convenience getters for trimmed text values.
  String get society => societyController.text.trim();
  String get address => addressController.text.trim();
  String get city => cityController.text.trim();
  String get locality => localityController.text.trim();
  String get rent => rentController.text.trim();
  String get deposit => depositController.text.trim();
  String get maintenance => maintenanceController.text.trim();
  String get typicalDay => typicalDayController.text.trim();
  String get floor => floorController.text.trim();
  String get totalFloors => totalFloorsController.text.trim();

  /// The range the server accepts; it refuses the whole listing outside it.
  static const floorMin = -5, totalFloorsMin = 0, floorMax = 200;
  bool get floorIsValid => _isEmptyOrIn(floor, floorMin, floorMax);
  bool get totalFloorsIsValid =>
      _isEmptyOrIn(totalFloors, totalFloorsMin, floorMax);

  static bool _isEmptyOrIn(String text, int min, int max) {
    if (text.isEmpty) return true;
    final value = int.tryParse(text);
    return value != null && value >= min && value <= max;
  }

  String get otherChargesDescription =>
      otherChargesDescriptionController.text.trim();

  int get bedrooms => flatConfig.contains('1')
      ? 1
      : flatConfig.contains('3')
      ? 3
      : flatConfig.contains('4')
      ? 4
      : 2;

  /// Total monthly outflow (rent + recurring charges) used for the cost summary.
  double get totalMonthlyOutflow {
    final rentValue = double.tryParse(rent) ?? 0;
    final maintenanceValue = double.tryParse(maintenance) ?? 0;
    final electricityValue = electricityIncluded == 'separate'
        ? (double.tryParse(electricityEstController.text.trim()) ?? 0)
        : 0;
    final cook = double.tryParse(cookCostController.text.trim()) ?? 0;
    final maid = double.tryParse(maidCostController.text.trim()) ?? 0;
    final other = double.tryParse(otherChargesController.text.trim()) ?? 0;
    return rentValue +
        maintenanceValue +
        electricityValue +
        cook +
        maid +
        other;
  }

  /// Whether the given [step] has the minimum required input to advance.
  bool canProceed(int step) {
    return switch (step) {
      0 => society.isNotEmpty && city.isNotEmpty && locality.isNotEmpty,
      3 => roomPhotoUrls.length >= 2,
      4 => floorIsValid && totalFloorsIsValid,
      5 =>
        rent.isNotEmpty &&
            double.tryParse(rent) != null &&
            (electricityIncluded != 'separate' ||
                (electricityEstController.text.trim().isNotEmpty &&
                    double.tryParse(electricityEstController.text.trim()) !=
                        null)),
      1 || 2 || 6 || 7 => true,
      _ => false,
    };
  }

  /// Whether the form has the minimum data required to publish a listing
  /// (location, ≥2 photos, floors in range, valid rent / electricity when
  /// separate).
  bool get canPublish => [0, 3, 4, 5].every(canProceed);

  /// The furnishing level the owner's picks say, or null when they say none.
  /// `furnished` and `semi_furnished` are the picks that carry a level. No pick
  /// is not `unfurnished`: the owner may simply not have answered. A stored
  /// `unfurnished` (no chip shows it) is kept while the owner picks nothing.
  FurnishingLevel? get furnishingLevel {
    for (final level in const [
      FurnishingLevel.furnished,
      FurnishingLevel.semiFurnished,
      FurnishingLevel.unfurnished,
    ]) {
      if (roomFurnishing.contains(level.wire)) return level;
    }
    return keptFurnishingLevel;
  }

  /// Build the [ListingCreateRequest] from current form state.
  ListingCreateRequest toRequest() {
    final features = [
      ...roomFurnishing,
      ...roomFeatures,
      ...flatAmenities,
      ...societyAmenities,
    ];
    if (videoTourUrl != null && !features.contains('video_tour')) {
      features.add('video_tour');
    }

    return ListingCreateRequest(
      title: '$flatConfig in $society',
      description: typicalDay.isEmpty ? null : typicalDay,
      city: city.isEmpty ? null : city,
      locality: locality.isEmpty ? null : locality,
      subLocality: society.isEmpty ? null : society,
      monthlyRent: double.parse(rent),
      securityDeposit: double.tryParse(deposit),
      maintenanceCharges: double.tryParse(maintenance),
      areaSqft: null,
      bedrooms: bedrooms,
      // The form has no bathrooms control, so none is sent: a placeholder would
      // be stored and shown as real listing data.
      features: features,
      furnishingLevel: furnishingLevel,
      tags: societyVibeTags.toList(growable: false),
      mainImageUrl: roomPhotoUrls.isNotEmpty ? roomPhotoUrls.first : null,
      imageUrls: roomPhotoUrls,
      availableFrom: availableFrom,
      genderPreference: genderPreference,
      sharingType: roomType,
      societyType: societyType,
      societyAmenities: societyAmenities.toList(growable: false),
      societyVibeTags: societyVibeTags.toList(growable: false),
      videoTourUrl: videoTourUrl,
      fullAddress: address.isEmpty ? null : address,
      floorNumber: int.tryParse(floor),
      totalFloors: int.tryParse(totalFloors),
      ageMin: ageMin.round(),
      ageMax: ageMax.round(),
      nonNegotiables: nonNegotiables.toList(growable: false),
      electricityIncluded: electricityIncluded,
      electricityEst: double.tryParse(electricityEstController.text.trim()),
      cookCost: double.tryParse(cookCostController.text.trim()),
      maidCost: double.tryParse(maidCostController.text.trim()),
      setupCost: double.tryParse(setupCostController.text.trim()),
      kitchenType: kitchenType,
      ventilationType: ventilationType,
      windowsCount: _clampInt(windowsController.text.trim(), 0, 100),
      ventilationShafts: _clampInt(
        ventilationShaftsController.text.trim(),
        0,
        50,
      ),
      otherCharges: double.tryParse(otherChargesController.text.trim()),
      otherChargesDescription: otherChargesDescription.isEmpty
          ? null
          : otherChargesDescription,
    );
  }

  static int? _clampInt(String value, int min, int max) {
    final parsed = int.tryParse(value);
    if (parsed == null) return null;
    return parsed.clamp(min, max);
  }

  /// Returns a brief summary of data for the step just completed.
  String? stepSummary(
    AppLocalizations locale,
    int step,
    String Function(String key, String id) catalogLabel,
  ) {
    if (step == 0) return null;
    return switch (step) {
      1 =>
        society.isNotEmpty
            ? locale.listingSummaryLocation(society, city)
            : null,
      2 => locale.listingSummarySociety(
        catalogLabel('flatmates_society_types', societyType),
      ),
      3 => locale.listingSummaryRoom(
        catalogLabel('flatmates_room_types', roomType),
        roomFurnishing.length,
      ),
      4 => locale.listingSummaryPhotos(roomPhotoUrls.length),
      5 => locale.listingSummaryFlat(flatConfig, floor.isEmpty ? '-' : floor),
      6 =>
        rent.isNotEmpty
            ? locale.listingSummaryCosts(FlatmatesPriceText.groupTyped(rent))
            : null,
      7 => locale.listingSummaryAbout(
        genderPreference == 'any'
            ? locale.genderAny
            : genderPreference == 'male'
            ? locale.genderMale
            : locale.genderFemale,
        ageMin.round().toString(),
        ageMax.round().toString(),
      ),
      _ => null,
    };
  }
}
