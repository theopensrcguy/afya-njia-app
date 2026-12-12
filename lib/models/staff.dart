/// A person who can sign in on the counter phone: the owner or a helper.
class Staff {
  const Staff({required this.id, required this.name, required this.role, this.permissions = const [], this.mustChangePin = false, this.locale, this.otherShops = 0, this.subscription, this.canPayOnline = false, this.shopName, this.isSaolaWorkspace = false, this.isWarehouse = false, this.isSaolaAdmin = false, this.insurers = const [], this.receipt, this.paymentModes = const [], this.pharmacyId, this.photoUrl, this.hasChain = false, this.email, this.phone, this.ownershipOffers = const []});

  final int id;
  final String name;

  /// v0.59.15 the person's own photo (null: their initials are shown).
  final String? photoUrl;
  final String role; // 'owner' | 'helper'

  /// What this person may do right now (see core/permissions.dart). The
  /// server decides and enforces; the app uses this only to show or hide
  /// buttons, and re-reads it on every home load (GET me).
  final List<String> permissions;

  /// True when the PIN was set by someone else (the owner): it's temporary,
  /// and the person must choose their own before doing anything else.
  final bool mustChangePin;

  /// 'sw' or 'en': this person's language, the same on every phone and on the web.
  final String? locale;

  /// This person's places in other shops (one number, one PIN). Badili duka shows when > 0.
  final int otherShops;

  /// v0.60 an owner of 2+ shops on this number: "Maduka yote" shows them side by side.
  final bool hasChain;

  /// Where this shop stands with paying: {status, ends_on, days_left, read_only, warn, message}.
  final Map<String, dynamic>? subscription;

  /// "Lipia kwa simu" can be offered to this person for this shop.
  final bool canPayOnline;

  /// The shop this sign-in is for (the home header shows it).
  final String? shopName;

  /// Signed in to Saola's own workspace: not a shop, so home shows the Saola
  /// summary instead of sales (v0.46.1).
  final bool isSaolaWorkspace;

  /// v0.63.1 the business ghala: no Uza; home is the warehouse's summary.
  final bool isWarehouse;

  /// A Saola admin (in any place).
  final bool isSaolaAdmin;

  /// Mipangilio (v0.52): the insurers this shop takes (the till offers these).
  final List<String> insurers;

  /// What this shop puts on its receipts: {name, location, phone, logo_url, tin, footer, show_seller}.
  final Map<String, dynamic>? receipt;

  /// v0.54 Njia za malipo: what the checkout offers, in the shop's order:
  /// [{key, method, mode_id, label, number}]. Empty from older servers.
  final List<Map<String, dynamic>> paymentModes;

  /// v0.56: which shop, so what the phone keeps for selling offline stays per shop.
  final int? pharmacyId;

  /// v0.65 my account: optional email, my number, and shops offered to this number (in any of my shops).
  final String? email;
  final String? phone;
  final List<Map<String, dynamic>> ownershipOffers;

  /// The shop's payment ended (after the grace days): can see, can't record.
  bool get readOnly => subscription?['read_only'] == true;

  bool get isOwner => role == 'owner';

  /// The owner can always; anyone else only with an active grant.
  bool can(String permission) => isOwner || permissions.contains(permission);

  factory Staff.fromJson(Map<String, dynamic> json) => Staff(
        id: json['id'] as int,
        name: json['name'] as String,
        role: json['role'] as String,
        permissions: ((json['permissions'] as List?) ?? const []).cast<String>(),
        mustChangePin: json['must_change_pin'] == true,
        locale: json['locale'] as String?,
        otherShops: (json['other_shops'] as num?)?.toInt() ?? 0,
        hasChain: json['has_chain'] == true,
        subscription: (json['subscription'] as Map?)?.cast<String, dynamic>(),
        canPayOnline: json['can_pay_online'] == true,
        shopName: json['shop_name'] as String?,
        pharmacyId: (json['pharmacy_id'] as num?)?.toInt(),
        photoUrl: json['photo_url'] as String?,
        isSaolaWorkspace: json['is_saola_workspace'] == true,
        isWarehouse: json['is_warehouse'] == true,
        isSaolaAdmin: json['is_saola_admin'] == true,
        insurers: ((json['insurers'] as List?) ?? const []).map((e) => '$e').toList(),
        receipt: (json['receipt'] as Map?)?.cast<String, dynamic>(),
        paymentModes: ((json['payment_modes'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList(),
        email: json['email'] as String?,
        phone: json['phone'] as String?,
        ownershipOffers: ((json['ownership_offers'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList(),
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'role': role, 'permissions': permissions, 'must_change_pin': mustChangePin, 'locale': locale, 'other_shops': otherShops, 'has_chain': hasChain, 'subscription': subscription, 'can_pay_online': canPayOnline, 'shop_name': shopName, 'is_saola_workspace': isSaolaWorkspace, 'is_warehouse': isWarehouse, 'is_saola_admin': isSaolaAdmin, 'insurers': insurers, 'receipt': receipt, 'payment_modes': paymentModes, 'pharmacy_id': pharmacyId, 'photo_url': photoUrl, 'email': email, 'phone': phone, 'ownership_offers': ownershipOffers};
}
