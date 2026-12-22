import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/models/order.dart';
import 'package:app/core/widgets/order_card.dart';

Order _sampleOrder({
  required String source,
  List<OrderItem> items = const [
    OrderItem(
      menuItemId: 'item-1',
      name: 'Hamburguesa',
      price: 25000,
      quantity: 1,
      emoji: '🍔',
    ),
  ],
}) => Order(
      id: 'order-$source',
      code: 'RM-TEST-$source',
      customerName: 'Cliente prueba',
      customerPhone: '3001234567',
      type: OrderType.delivery,
      tableNumber: null,
      items: items,
      subtotal: 25000,
      tax: 0,
      total: 25000,
      status: OrderStatus.pending,
      paymentStatus: PaymentStatus.pending,
      paymentMethod: PaymentMethod.cash,
      notes: '',
      createdAt: DateTime(2026, 11, 25, 13, 30),
      updatedAt: DateTime(2026, 11, 25, 13, 30),
      source: source,
      synced: true,
    );

void main() {
  testWidgets('los pedidos de la web usan un tono azul distinto', (tester) async {
    final webOrder = _sampleOrder(source: 'web');
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: OrderCard(order: webOrder))),
    );

    final material = find.ancestor(
      of: find.text(webOrder.code),
      matching: find.byType(Material),
    ).evaluate().first.widget as Material;
    expect(material.color, const Color(0xFFF0F9FF));
    expect(find.text('Web'), findsOneWidget);
    expect(find.byType(OrderStatusTimelineCompact), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(OrderStatusTimelineCompact),
        matching: find.text('Pendiente'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('el resumen del pedido ocupa hasta 3 líneas con +N más', (
    tester,
  ) async {
    final order = _sampleOrder(
      source: 'app',
      items: const [
        OrderItem(
          menuItemId: 'item-1',
          name: 'Hamburguesa especial',
          price: 25000,
          quantity: 1,
          emoji: '🍔',
        ),
        OrderItem(
          menuItemId: 'item-2',
          name: 'Papas fritas',
          price: 8000,
          quantity: 1,
          emoji: '🍟',
        ),
        OrderItem(
          menuItemId: 'item-3',
          name: 'Malteada de chocolate',
          price: 12000,
          quantity: 1,
          emoji: '🥤',
        ),
        OrderItem(
          menuItemId: 'item-4',
          name: 'Ensalada cesar',
          price: 18000,
          quantity: 1,
          emoji: '🥗',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 292, child: OrderCard(order: order)),
          ),
        ),
      ),
    );

    final summaryFinder = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.textSpan != null &&
          widget.textSpan!.toPlainText().contains('Hamburguesa especial'),
    );
    expect(summaryFinder, findsOneWidget);

    final summary = tester.widget<Text>(summaryFinder);
    expect(summary.maxLines, 3);
    expect(summary.overflow, TextOverflow.ellipsis);
    final plainText = summary.textSpan!.toPlainText();
    expect(RegExp(r'\+\d+ más$').hasMatch(plainText), isTrue);
    expect(plainText, isNot(contains('Ensalada cesar')));

    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: summaryFinder, matching: find.byType(RichText)),
    );
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: plainText.length),
    );
    final lineCount = boxes.map((box) => box.top.round()).toSet().length;
    expect(lineCount, greaterThan(1));
    expect(lineCount, lessThanOrEqualTo(3));
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets('el resumen usa las 3 líneas para mostrar más de 3 productos', (
    tester,
  ) async {
    final order = _sampleOrder(
      source: 'app',
      items: const [
        OrderItem(
          menuItemId: 'i1',
          name: 'Samba',
          price: 1000,
          quantity: 1,
          emoji: '🍽️',
        ),
        OrderItem(
          menuItemId: 'i2',
          name: 'Celular',
          price: 1000,
          quantity: 1,
          emoji: '📱',
        ),
        OrderItem(
          menuItemId: 'i3',
          name: 'Jojoto',
          price: 1000,
          quantity: 1,
          emoji: '🌽',
        ),
        OrderItem(
          menuItemId: 'i4',
          name: 'Cafe',
          price: 1000,
          quantity: 1,
          emoji: '☕',
        ),
        OrderItem(
          menuItemId: 'i5',
          name: 'Agua',
          price: 1000,
          quantity: 1,
          emoji: '💧',
        ),
        OrderItem(
          menuItemId: 'i6',
          name: 'Jugo',
          price: 1000,
          quantity: 1,
          emoji: '🧃',
        ),
        OrderItem(
          menuItemId: 'i7',
          name: 'Refresco',
          price: 1000,
          quantity: 1,
          emoji: '🥤',
        ),
        OrderItem(
          menuItemId: 'i8',
          name: 'Papas',
          price: 1000,
          quantity: 1,
          emoji: '🍟',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 292, child: OrderCard(order: order)),
          ),
        ),
      ),
    );

    final summaryFinder = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.textSpan != null &&
          widget.textSpan!.toPlainText().contains('Samba'),
    );
    final summary = tester.widget<Text>(summaryFinder);
    final plainText = summary.textSpan!.toPlainText();
    final shownItems = RegExp(r'\d+× ').allMatches(plainText).length;
    expect(shownItems, greaterThan(3));
    expect(shownItems, lessThan(8));
    expect(RegExp(r'\+\d+ más').hasMatch(plainText), isTrue);

    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: summaryFinder, matching: find.byType(RichText)),
    );
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: plainText.length),
    );
    final lineCount = boxes.map((box) => box.top.round()).toSet().length;
    expect(lineCount, 3);
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets(
    'el resumen aprovecha las líneas aunque el siguiente plato sea largo',
    (tester) async {
      final order = _sampleOrder(
        source: 'app',
        items: const [
          OrderItem(
            menuItemId: 'i1',
            name: 'Samba',
            price: 1000,
            quantity: 1,
            emoji: '🍽️',
          ),
          OrderItem(
            menuItemId: 'i2',
            name: 'Celular',
            price: 1000,
            quantity: 1,
            emoji: '📱',
          ),
          OrderItem(
            menuItemId: 'i3',
            name: 'Jojoto',
            price: 1000,
            quantity: 1,
            emoji: '🌽',
          ),
          OrderItem(
            menuItemId: 'i4',
            name: 'Hamburguesa especial con queso y tocineta extra',
            price: 1000,
            quantity: 1,
            emoji: '🍔',
          ),
          OrderItem(
            menuItemId: 'i5',
            name: 'Papas',
            price: 1000,
            quantity: 1,
            emoji: '🍟',
          ),
          OrderItem(
            menuItemId: 'i6',
            name: 'Refresco',
            price: 1000,
            quantity: 1,
            emoji: '🥤',
          ),
          OrderItem(
            menuItemId: 'i7',
            name: 'Agua',
            price: 1000,
            quantity: 1,
            emoji: '💧',
          ),
          OrderItem(
            menuItemId: 'i8',
            name: 'Cafe',
            price: 1000,
            quantity: 1,
            emoji: '☕',
          ),
          OrderItem(
            menuItemId: 'i9',
            name: 'Jugo',
            price: 1000,
            quantity: 1,
            emoji: '🧃',
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(width: 292, child: OrderCard(order: order)),
            ),
          ),
        ),
      );

      final summaryFinder = find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.textSpan != null &&
            widget.textSpan!.toPlainText().contains('Samba'),
      );
      final summary = tester.widget<Text>(summaryFinder);
      final plainText = summary.textSpan!.toPlainText();
      expect(plainText, contains('1× Samba'));
      expect(plainText, contains('1× Celular'));
      expect(plainText, contains('1× Jojoto'));
      expect(plainText, contains('1× Hamburguesa'));
      expect(plainText, contains('…'));
      expect(RegExp(r'\+\d+ más$').hasMatch(plainText), isTrue);

      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: summaryFinder, matching: find.byType(RichText)),
      );
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: plainText.length),
      );
      final lineCount = boxes.map((box) => box.top.round()).toSet().length;
      expect(lineCount, greaterThan(1));
      expect(lineCount, lessThanOrEqualTo(3));
      expect(paragraph.didExceedMaxLines, isFalse);
    },
  );

  testWidgets('varios OrderCard en fila horizontal dentro de ListView se renderizan', (
    tester,
  ) async {
    final orderA = _sampleOrder(source: 'app');
    final orderB = _sampleOrder(source: 'web');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 292, child: OrderCard(order: orderA)),
                    const SizedBox(width: 10),
                    SizedBox(width: 292, child: OrderCard(order: orderB)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(OrderCard), findsNWidgets(2));
    expect(find.text(orderA.code), findsOneWidget);
    expect(find.text(orderB.code), findsOneWidget);
    expect(tester.getSize(find.byType(OrderCard).first).height, greaterThan(0));
    expect(tester.getSize(find.byType(OrderCard).last).height, greaterThan(0));
  });

  testWidgets('si todo cabe en 3 líneas muestra todos los productos', (
    tester,
  ) async {
    final order = _sampleOrder(
      source: 'app',
      items: const [
        OrderItem(
          menuItemId: 'i1',
          name: 'Samba',
          price: 1000,
          quantity: 1,
          emoji: '🍽️',
        ),
        OrderItem(
          menuItemId: 'i2',
          name: 'Agua',
          price: 1000,
          quantity: 1,
          emoji: '💧',
        ),
        OrderItem(
          menuItemId: 'i3',
          name: 'Cafe',
          price: 1000,
          quantity: 1,
          emoji: '☕',
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 292, child: OrderCard(order: order)),
          ),
        ),
      ),
    );

    final summaryFinder = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.textSpan != null &&
          widget.textSpan!.toPlainText().contains('Samba'),
    );
    final summary = tester.widget<Text>(summaryFinder);
    final plainText = summary.textSpan!.toPlainText();
    expect(plainText, contains('Agua'));
    expect(plainText, contains('Cafe'));
    expect(plainText, isNot(contains('más')));

    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: summaryFinder, matching: find.byType(RichText)),
    );
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: plainText.length),
    );
    final lineCount = boxes.map((box) => box.top.round()).toSet().length;
    expect(lineCount, greaterThan(1));
    expect(lineCount, lessThanOrEqualTo(3));
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets('los pedidos del local mantienen el tono normal', (tester) async {
    final localOrder = _sampleOrder(source: 'app');
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: OrderCard(order: localOrder))),
    );

    final material = find.ancestor(
      of: find.text(localOrder.code),
      matching: find.byType(Material),
    ).evaluate().first.widget as Material;
    expect(material.color, Colors.white);
    expect(find.text('Web'), findsNothing);
  });
}
