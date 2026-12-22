enum OrderStatus {
  pending('Pendiente'),
  confirmed('Confirmado'),
  preparing('En preparación'),
  ready('Listo'),
  sent('Enviado'),
  delivered('Entregado'),
  cancelled('Cancelado');

  const OrderStatus(this.label);

  final String label;

  static OrderStatus fromName(String? value) => OrderStatus.values.firstWhere(
        (status) => status.name == value,
        orElse: () => OrderStatus.pending,
      );

  bool get isActive =>
      this != OrderStatus.delivered &&
      this != OrderStatus.sent &&
      this != OrderStatus.cancelled;

  OrderStatus? get next => switch (this) {
        OrderStatus.pending => OrderStatus.confirmed,
        OrderStatus.confirmed => OrderStatus.preparing,
        OrderStatus.preparing => OrderStatus.ready,
        OrderStatus.ready => OrderStatus.delivered,
        OrderStatus.sent ||
        OrderStatus.delivered ||
        OrderStatus.cancelled =>
          null,
      };

  OrderStatus? nextFor(OrderType type) => switch (this) {
        OrderStatus.pending => OrderStatus.confirmed,
        OrderStatus.confirmed => OrderStatus.preparing,
        OrderStatus.preparing => OrderStatus.ready,
        OrderStatus.ready =>
          type == OrderType.delivery ? OrderStatus.sent : OrderStatus.delivered,
        OrderStatus.sent ||
        OrderStatus.delivered ||
        OrderStatus.cancelled =>
          null,
      };
}

/// Pasos que muestra el recorrido de un pedido, compartido por el detalle y la
/// versión compacta de la lista. Los domicilios terminan en `sent`, el resto en
/// `delivered`.
List<OrderStatus> orderStatusTimeline(OrderType type) =>
    type == OrderType.delivery
        ? const [
            OrderStatus.pending,
            OrderStatus.confirmed,
            OrderStatus.preparing,
            OrderStatus.ready,
            OrderStatus.sent,
          ]
        : const [
            OrderStatus.pending,
            OrderStatus.confirmed,
            OrderStatus.preparing,
            OrderStatus.ready,
            OrderStatus.delivered,
          ];

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String) {
    final raw = value.trim();
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }
  if (value is num) {
    // Milisegundos desde epoch.
    return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true).toLocal();
  }
  // Firestore Timestamp (cloud_firestore) expone toDate().
  try {
    final dynamic ts = value;
    final date = ts.toDate();
    if (date is DateTime) return date;
  } catch (_) {}
  if (value is Map) {
    final seconds = value['_seconds'] ?? value['seconds'];
    final nanos = value['_nanoseconds'] ?? value['nanoseconds'] ?? 0;
    if (seconds is num) {
      final ms = (seconds * 1000) + ((nanos is num ? nanos : 0) / 1000000);
      return DateTime.fromMillisecondsSinceEpoch(ms.round(), isUtc: true).toLocal();
    }
  }
  return null;
}

enum OrderType {
  pickup('Para recoger'),
  delivery('Domicilio'),
  table('En mesa');

  const OrderType(this.label);

  final String label;

  static OrderType fromName(String? value) => OrderType.values.firstWhere(
        (type) => type.name == value,
        orElse: () => OrderType.pickup,
      );
}

enum PaymentMethod {
  cash('Efectivo'),
  card('Tarjeta'),
  nequi('Nequi'),
  daviplata('Daviplata');

  const PaymentMethod(this.label);

  final String label;

  static PaymentMethod fromName(String? value) =>
      PaymentMethod.values.firstWhere(
        (method) => method.name == value,
        orElse: () => PaymentMethod.cash,
      );
}

enum PaymentStatus {
  pending('Pendiente'),
  paid('Pagado'),
  refunded('Reembolsado');

  const PaymentStatus(this.label);

  final String label;

  static PaymentStatus fromName(String? value) =>
      PaymentStatus.values.firstWhere(
        (status) => status.name == value,
        orElse: () => PaymentStatus.pending,
      );
}

class OrderPayment {
  const OrderPayment({
    required this.method,
    required this.amount,
    this.note = '',
  });

  final PaymentMethod method;
  final double amount;
  final String note;

  Map<String, dynamic> toJson() => {
        'method': method.name,
        'amount': amount,
        'note': note,
      };

  factory OrderPayment.fromJson(Map<String, dynamic> json) => OrderPayment(
        method: PaymentMethod.fromName(json['method'] as String?),
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        note: json['note'] as String? ?? '',
      );
}

class OrderCharge {
  const OrderCharge({required this.amount, this.note = ''});

  final double amount;
  final String note;

  Map<String, dynamic> toJson() => {'amount': amount, 'note': note};

  factory OrderCharge.fromJson(Map<String, dynamic> json) => OrderCharge(
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        note: json['note'] as String? ?? '',
      );
}

class OrderAuditEntry {
  const OrderAuditEntry({
    required this.action,
    required this.timestamp,
    this.actorId,
    this.actorName,
    this.detail = '',
  });

  final String action;
  final DateTime timestamp;
  final String? actorId;
  final String? actorName;
  final String detail;

  Map<String, dynamic> toJson() => {
        'action': action,
        'timestamp': timestamp.toIso8601String(),
        'actorId': actorId,
        'actorName': actorName,
        'detail': detail,
      };

  factory OrderAuditEntry.fromJson(Map<String, dynamic> json) =>
      OrderAuditEntry(
        action: json['action'] as String? ?? '',
        timestamp: _parseDate(json['timestamp']) ?? DateTime.now(),
        actorId: json['actorId'] as String?,
        actorName: json['actorName'] as String?,
        detail: json['detail'] as String? ?? '',
      );
}

class OrderItemOption {
  const OrderItemOption({
    required this.groupId,
    required this.groupName,
    required this.optionId,
    required this.optionName,
    this.priceDelta = 0,
  });

  final String groupId;
  final String groupName;
  final String optionId;
  final String optionName;
  final double priceDelta;

  Map<String, dynamic> toJson() => {
        'groupId': groupId,
        'groupName': groupName,
        'optionId': optionId,
        'optionName': optionName,
        'priceDelta': priceDelta,
      };

  factory OrderItemOption.fromJson(Map<String, dynamic> json) => OrderItemOption(
        groupId: json['groupId'] as String? ?? '',
        groupName: json['groupName'] as String? ?? '',
        optionId: json['optionId'] as String? ?? '',
        optionName: json['optionName'] as String? ?? '',
        priceDelta: (json['priceDelta'] as num?)?.toDouble() ?? 0,
      );
}

class OrderItem {
  const OrderItem({
    required this.menuItemId,
    required this.name,
    required this.price,
    required this.quantity,
    required this.emoji,
    this.imageUrl = '',
    this.selectedOptions = const [],
  });

  final String menuItemId;
  final String name;
  final double price;
  final int quantity;
  final String emoji;
  final String imageUrl;
  final List<OrderItemOption> selectedOptions;

  double get optionsDelta =>
      selectedOptions.fold<double>(0, (sum, o) => sum + o.priceDelta);

  double get unitPrice => price + optionsDelta;

  double get subtotal => unitPrice * quantity;

  String get optionsLabel =>
      selectedOptions.map((o) => o.optionName).where((n) => n.isNotEmpty).join(', ');

  String get displayName =>
      optionsLabel.isEmpty ? name : '$name ($optionsLabel)';

  Map<String, dynamic> toJson() => {
        'menuItemId': menuItemId,
        'name': name,
        'price': price,
        'quantity': quantity,
        'emoji': emoji,
        'imageUrl': imageUrl,
        if (selectedOptions.isNotEmpty)
          'selectedOptions': selectedOptions.map((o) => o.toJson()).toList(),
      };

  factory OrderItem.fromJson(Map<String, dynamic> json) => OrderItem(
        menuItemId: json['menuItemId'] as String? ?? '',
        name: json['name'] as String? ?? '',
        price: (json['price'] as num?)?.toDouble() ?? 0,
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
        emoji: json['emoji'] as String? ?? '🍽️',
        imageUrl: json['imageUrl'] as String? ?? '',
        selectedOptions: (json['selectedOptions'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(OrderItemOption.fromJson)
            .where((o) => o.optionId.isNotEmpty || o.optionName.isNotEmpty)
            .toList(),
      );
}

class Order {
  const Order({
    required this.id,
    required this.code,
    required this.customerName,
    required this.customerPhone,
    this.deliveryAddress = '',
    required this.type,
    required this.tableNumber,
    required this.items,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.status,
    required this.paymentStatus,
    required this.paymentMethod,
    this.payments = const [],
    this.surcharges = const [],
    this.deliveryFee = 0,
    this.tip = 0,
    required this.notes,
    required this.createdAt,
    required this.updatedAt,
    required this.source,
    required this.synced,
    this.inventoryDeducted = false,
    this.createdBy,
    this.createdByName,
    this.updatedBy,
    this.updatedByName,
    this.paidAt,
    this.paidBy,
    this.paidByName,
    this.paymentGroupId,
    this.auditLog = const [],
  });

  final String id;
  final String code;
  final String customerName;
  final String customerPhone;
  final String deliveryAddress;
  final OrderType type;
  final int? tableNumber;
  final List<OrderItem> items;
  final double subtotal;
  final double tax;
  final double total;
  final OrderStatus status;
  final PaymentStatus paymentStatus;
  final PaymentMethod paymentMethod;
  final List<OrderPayment> payments;
  /// Cargos adicionales. Se suman al cobro y a ventas.
  final List<OrderCharge> surcharges;
  /// Domicilio. Se suma al cobro pero se excluye de ventas.
  final double deliveryFee;
  /// Propina. Se suma al cobro pero se excluye de ventas.
  final double tip;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String source;
  final bool synced;

  /// Evita descontar dos veces el inventario del mismo pedido.
  final bool inventoryDeducted;

  /// Huella de auditoría: quién creó y quién actualizó por última vez.
  final String? createdBy;
  final String? createdByName;
  final String? updatedBy;
  final String? updatedByName;

  /// Momento y autor del cobro. Se guarda explícitamente porque `updatedAt`
  /// y `updatedByName` pueden cambiar con actualizaciones posteriores.
  final DateTime? paidAt;
  final String? paidBy;
  final String? paidByName;

  /// Identifica cobros agrupados (varios pedidos de la misma mesa pagados
  /// juntos). Null en pedidos cobrados individualmente o históricos.
  final String? paymentGroupId;

  final List<OrderAuditEntry> auditLog;

  int get itemCount => items.fold(0, (sum, item) => sum + item.quantity);

  double get surchargesTotal =>
      surcharges.fold(0, (sum, charge) => sum + charge.amount);

  /// Total realmente cobrado (base + cargos adicionales + domicilio + propina).
  double get chargedTotal => total + surchargesTotal + deliveryFee + tip;

  /// Total para ventas/reportes: incluye cargos adicionales, excluye domicilio y propina.
  double get salesTotal => total + surchargesTotal;

  /// Pedidos heredados no tenían `paidAt`; se usa la última actualización y,
  /// como último recurso, la creación, para no perderlos de los reportes.
  DateTime get paidAtOrFallback =>
      paidAt ??
      (paymentStatus == PaymentStatus.paid ? updatedAt : createdAt);

  String get paidByNameOrFallback {
    final name = paidByName?.trim();
    if (name != null && name.isNotEmpty) return name;
    if (source == 'web') return 'Web pública';
    final updated = updatedByName?.trim();
    if (updated != null && updated.isNotEmpty) return updated;
    final created = createdByName?.trim();
    if (created != null && created.isNotEmpty) return created;
    return 'Sin registro';
  }

  Order copyWith({
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    OrderType? type,
    int? tableNumber,
    bool clearTableNumber = false,
    List<OrderItem>? items,
    double? subtotal,
    double? tax,
    double? total,
    OrderStatus? status,
    PaymentStatus? paymentStatus,
    PaymentMethod? paymentMethod,
    List<OrderPayment>? payments,
    List<OrderCharge>? surcharges,
    double? deliveryFee,
    double? tip,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? synced,
    bool? inventoryDeducted,
    String? createdBy,
    String? createdByName,
    String? updatedBy,
    String? updatedByName,
    DateTime? paidAt,
    String? paidBy,
    String? paidByName,
    String? paymentGroupId,
    bool clearPaymentGroupId = false,
    List<OrderAuditEntry>? auditLog,
  }) {
    return Order(
      id: id,
      code: code,
      customerName: customerName ?? this.customerName,
      customerPhone: customerPhone ?? this.customerPhone,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      type: type ?? this.type,
      tableNumber: clearTableNumber ? null : (tableNumber ?? this.tableNumber),
      items: items ?? this.items,
      subtotal: subtotal ?? this.subtotal,
      tax: tax ?? this.tax,
      total: total ?? this.total,
      status: status ?? this.status,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      payments: payments ?? this.payments,
      surcharges: surcharges ?? this.surcharges,
      deliveryFee: deliveryFee ?? this.deliveryFee,
      tip: tip ?? this.tip,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      source: source,
      synced: synced ?? this.synced,
      inventoryDeducted: inventoryDeducted ?? this.inventoryDeducted,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedByName: updatedByName ?? this.updatedByName,
      paidAt: paidAt ?? this.paidAt,
      paidBy: paidBy ?? this.paidBy,
      paidByName: paidByName ?? this.paidByName,
      paymentGroupId:
          clearPaymentGroupId ? null : (paymentGroupId ?? this.paymentGroupId),
      auditLog: auditLog ?? this.auditLog,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'deliveryAddress': deliveryAddress,
        'type': type.name,
        'tableNumber': tableNumber,
        'items': items.map((item) => item.toJson()).toList(),
        'subtotal': subtotal,
        'tax': tax,
        'total': total,
        'status': status.name,
        'paymentStatus': paymentStatus.name,
        'paymentMethod': paymentMethod.name,
        'payments': payments.map((p) => p.toJson()).toList(),
        'surcharges': surcharges.map((c) => c.toJson()).toList(),
        'deliveryFee': deliveryFee,
        'tip': tip,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'source': source,
        'synced': synced,
        'inventoryDeducted': inventoryDeducted,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'updatedBy': updatedBy,
        'updatedByName': updatedByName,
        'paidAt': paidAt?.toIso8601String(),
        'paidBy': paidBy,
        'paidByName': paidByName,
        'paymentGroupId': paymentGroupId,
        'auditLog': auditLog.map((e) => e.toJson()).toList(),
      };

  factory Order.fromJson(Map<String, dynamic> json) => Order(
        id: json['id'] as String? ?? '',
        code: json['code'] as String? ?? '',
        customerName: json['customerName'] as String? ?? '',
        customerPhone: json['customerPhone'] as String? ?? '',
        deliveryAddress: json['deliveryAddress'] as String? ?? '',
        type: OrderType.fromName(json['type'] as String?),
        tableNumber: (json['tableNumber'] as num?)?.toInt(),
        items: (json['items'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(OrderItem.fromJson)
            .toList(),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        tax: (json['tax'] as num?)?.toDouble() ?? 0,
        total: (json['total'] as num?)?.toDouble() ?? 0,
        status: OrderStatus.fromName(json['status'] as String?),
        paymentStatus: PaymentStatus.fromName(json['paymentStatus'] as String?),
        paymentMethod: PaymentMethod.fromName(json['paymentMethod'] as String?),
        payments: (json['payments'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(OrderPayment.fromJson)
            .toList(),
        surcharges: (json['surcharges'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(OrderCharge.fromJson)
            .toList(),
        deliveryFee: (json['deliveryFee'] as num?)?.toDouble() ?? 0,
        tip: (json['tip'] as num?)?.toDouble() ?? 0,
        notes: json['notes'] as String? ?? '',
        createdAt: _parseDate(json['createdAt']) ?? DateTime.now(),
        updatedAt: _parseDate(json['updatedAt']) ?? DateTime.now(),
        source: json['source'] as String? ?? 'app',
        synced: json['synced'] as bool? ?? true,
        inventoryDeducted: json['inventoryDeducted'] as bool? ?? false,
        createdBy: json['createdBy'] as String?,
        createdByName: json['createdByName'] as String?,
        updatedBy: json['updatedBy'] as String?,
        updatedByName: json['updatedByName'] as String?,
        paidAt: _parseDate(json['paidAt']),
        paidBy: json['paidBy'] as String?,
        paidByName: json['paidByName'] as String?,
        paymentGroupId: json['paymentGroupId'] as String?,
        auditLog: (json['auditLog'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(OrderAuditEntry.fromJson)
            .toList(),
      );
}

class CartLine {
  const CartLine({
    required this.menuItemId,
    required this.name,
    required this.price,
    required this.quantity,
    required this.emoji,
    this.imageUrl = '',
    this.selectedOptions = const [],
  });

  final String menuItemId;
  final String name;
  final double price;
  final int quantity;
  final String emoji;
  final String imageUrl;
  final List<OrderItemOption> selectedOptions;

  String get cartKey {
    if (selectedOptions.isEmpty) return menuItemId;
    final sig = selectedOptions.map((o) => '${o.groupId}:${o.optionId}').toList()..sort();
    return '$menuItemId|${sig.join("|")}';
  }

  double get unitPrice => price + selectedOptions.fold<double>(0, (sum, o) => sum + o.priceDelta);

  double get total => unitPrice * quantity;

  CartLine copyWith({int? quantity, List<OrderItemOption>? selectedOptions}) => CartLine(
        menuItemId: menuItemId,
        name: name,
        price: price,
        quantity: quantity ?? this.quantity,
        emoji: emoji,
        imageUrl: imageUrl,
        selectedOptions: selectedOptions ?? this.selectedOptions,
      );
}
