/// One way to sell a product: "kadi = 10 tablets for TSh 500".
///
/// Stock is counted in the smallest unit (baseQuantity 1). Sizes are per
/// product (a kadi of Coartem is 24), so nothing in the app assumes 10.
class ProductUnit {
  const ProductUnit({this.id, required this.name, required this.baseQuantity, required this.price});

  /// Null only for the stand-in base unit made for an older server.
  final int? id;
  final String name;
  final int baseQuantity;
  final int price; // TSh for ONE of this unit

  factory ProductUnit.fromJson(Map<String, dynamic> json) => ProductUnit(
        id: json['id'] as int?,
        name: json['name'] as String,
        baseQuantity: json['base_quantity'] as int,
        price: json['price'] as int,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'base_quantity': baseQuantity, 'price': price};

  bool sameAs(ProductUnit other) => id != null ? id == other.id : name == other.name;
}

/// A product as the counter sees it: name, price, and how much can be sold now.
///
/// [onHand] already excludes expired batches (the server works it out), so the
/// app never has to think about expiry when selling.
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.baseUnit,
    required this.unitPrice,
    required this.onHand,
    required this.lowStock,
    this.nextExpiry,
    this.suggested = false,
    this.units = const [],
    this.photoUrl,
    this.form,
    this.rxClass = 'none',
    this.usualDose,
    this.takesDose,
    this.doseMode,
    this.doseKind,
    this.doseCalc,
  });

  /// v0.57 none | prescription | controlled: does it need a doctor's prescription?
  final String rxClass;

  /// v0.57 The dose this shop gives most often ({amount, unit, times, days, food, note}): the till's suggestion.
  final Map<String, dynamic>? usualDose;

  bool get needsRx => rxClass == 'prescription' || rxClass == 'controlled';

  /// v0.57.4 Offer "Jinsi ya kutumia" at the till? The server decides (Aina, form, units,
  /// the product's own switch). Null from an older server: the app's own guess applies.
  final bool? takesDose;

  /// yes | no | null: the product's own switch, when the rules got it wrong.
  final String? doseMode;

  /// v0.57.6 How a dose is counted: unit | syrup (ml) | drops | cream (paka) | injection | none.
  /// Null from an older server: counted in its own unit, as before.
  final String? doseKind;

  /// v0.66 {drug, mg, ml}: the till offers "Kokotoa kwa uzito" (approved rules only; ml null = a tablet).
  final Map<String, dynamic>? doseCalc;

  /// The product's photo (v0.46.1), when it has one.
  final String? photoUrl;

  /// tablet, capsule, syrup… (v0.49): which pack icon to draw when there's no photo.
  final String? form;

  final int id;
  final String name;
  final String baseUnit;
  final int unitPrice; // TSh per base unit
  final int onHand; // sellable base units
  final bool lowStock;
  final DateTime? nextExpiry;

  /// True when the server offered this because the typed name looked like it
  /// ("parcetamol" -> Paracetamol), not because it matched. Shown under
  /// "Je, ulimaanisha...?" and never added to the basket without a tap.
  final bool suggested;

  /// Ways to sell it, smallest first. Never empty (see fromJson).
  final List<ProductUnit> units;

  /// What a tap adds: the smallest unit. One tap on "Kadi" switches it.
  ProductUnit get defaultUnit => units.first;

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as int,
        name: json['name'] as String,
        baseUnit: json['base_unit'] as String,
        unitPrice: json['unit_price'] as int,
        onHand: json['on_hand'] as int,
        lowStock: json['low_stock'] as bool,
        nextExpiry: json['next_expiry'] == null ? null : DateTime.parse(json['next_expiry'] as String),
        // "== true" instead of a cast: an older server without this field still works.
        suggested: json['suggested'] == true,
        units: _units(json),
        photoUrl: json['photo_url'] as String?,
        form: json['form'] as String?,
        rxClass: (json['rx_class'] as String?) ?? 'none',
        usualDose: (json['usual_dose'] as Map?)?.cast<String, dynamic>(),
        takesDose: json['takes_dose'] as bool?,
        doseMode: json['dose_mode'] as String?,
        doseKind: json['dose_kind'] as String?,
        doseCalc: (json['dose_calc'] as Map?)?.cast<String, dynamic>(),
      );

  /// v0.66.11 For a saved cart: the product as it was, used if the phone is offline when it's reopened.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'base_unit': baseUnit,
        'unit_price': unitPrice,
        'on_hand': onHand,
        'low_stock': lowStock,
        'next_expiry': nextExpiry?.toIso8601String(),
        'units': [for (final u in units) u.toJson()],
        'photo_url': photoUrl,
        'form': form,
        'rx_class': rxClass,
        'usual_dose': usualDose,
        'takes_dose': takesDose,
        'dose_mode': doseMode,
        'dose_kind': doseKind,
        'dose_calc': doseCalc,
      };

  /// An older server sends no units: sell by the base unit at the base price.
  static List<ProductUnit> _units(Map<String, dynamic> json) {
    final list = ((json['units'] as List?) ?? const []).cast<Map<String, dynamic>>().map(ProductUnit.fromJson).toList();
    if (list.isNotEmpty) return list;
    return [ProductUnit(name: json['base_unit'] as String, baseQuantity: 1, price: json['unit_price'] as int)];
  }
}
