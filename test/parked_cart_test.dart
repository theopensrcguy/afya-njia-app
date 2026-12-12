import 'package:afya_njia_app/features/sale/cart.dart';
import 'package:afya_njia_app/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

/// v0.66.11 A basket put aside comes back as it was, and says what changed.
Product product(int id, String name, {int price = 100, int onHand = 100}) => Product(
      id: id,
      name: name,
      baseUnit: 'kipande',
      unitPrice: price,
      onHand: onHand,
      lowStock: false,
      units: [ProductUnit(id: id * 10, name: 'kipande', baseQuantity: 1, price: price)],
    );

void main() {
  test('a saved basket comes back the same when nothing changed', () {
    final cart = Cart()..add(product(1, 'Kondomu', price: 1000), 2)..add(product(2, 'ORS', price: 500));
    cart.setDiscount(100);
    final saved = cart.toSaved();

    final back = Cart();
    final changes = back.restoreSaved(saved, {1: product(1, 'Kondomu', price: 1000), 2: product(2, 'ORS', price: 500)});
    expect(changes, isEmpty);
    expect(back.itemCount, 2);
    expect(back.quantityOf(1), 2);
    expect(back.total, 2400);
  });

  test('a new price, less stock, and a product gone are all said', () {
    final cart = Cart()
      ..add(product(1, 'Omeprazole', price: 100), 5)
      ..add(product(2, 'Diclopar', price: 100, onHand: 10), 3)
      ..add(product(3, 'Alben'));
    final saved = cart.toSaved();

    final back = Cart();
    final changes = back.restoreSaved(saved, {
      1: product(1, 'Omeprazole', price: 150),
      2: product(2, 'Diclopar', price: 100, onHand: 1),
    });
    expect(changes.length, 3);
    expect(changes.join(' '), contains('150'));
    expect(back.quantityOf(1), 5);
    expect(back.lines.firstWhere((l) => l.product.id == 1).unit.price, 150);
    expect(back.quantityOf(2), 1);
    expect(back.quantityOf(3), 0);
  });

  test('with no network it comes back as it was saved', () {
    final cart = Cart()..add(product(1, 'ORS', price: 500), 2);
    final back = Cart();
    expect(back.restoreSaved(cart.toSaved(), null), isEmpty);
    expect(back.total, 1000);
  });
}
