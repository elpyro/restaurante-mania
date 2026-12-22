import '../../core/widgets/file_image_stub.dart' if (dart.library.io) '../../core/widgets/file_image_io.dart' as file_image;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data/repository.dart';
import '../../core/models/category.dart';
import '../../core/models/menu_item.dart';
import '../../core/models/order.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';

/// Categorías visibles al tomar pedidos: las que tienen platos disponibles y
/// un orden positivo. Las vacías siguen sirviendo para organizar el catálogo
/// en el administrador, pero no se ofrecen al mesero.
List<Category> categoriesForOrderMenu(
  Iterable<Category> categories,
  Iterable<MenuItem> availableItems,
) {
  return categories
      .where(
        (category) =>
            category.order > 0 &&
            availableItems.any((item) => item.categoryId == category.id),
      )
      .toList();
}

class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({
    super.key,
    this.initialTableNumber,
    this.orderToEdit,
    this.initialCustomerName,
    this.initialCustomerPhone,
    this.initialDeliveryAddress,
    this.initialType,
  });

  final int? initialTableNumber;
  final Order? orderToEdit;
  final String? initialCustomerName;
  final String? initialCustomerPhone;
  final String? initialDeliveryAddress;
  final OrderType? initialType;

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  final Map<String, CartLine> _cart = {};
  final _searchController = TextEditingController();
  String _categoryId = 'all';
  final Map<String, Map<String, List<String>>> _lastOptionSelection = {};

  @override
  void initState() {
    super.initState();
    final order = widget.orderToEdit;
    if (order != null) {
      for (final item in order.items) {
        final line = CartLine(
          menuItemId: item.menuItemId,
          name: item.name,
          price: item.price,
          quantity: item.quantity,
          emoji: item.emoji,
          imageUrl: item.imageUrl,
          selectedOptions: item.selectedOptions,
        );
        _cart[line.cartKey] = line;
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  int get _count => _cart.values.fold(0, (sum, line) => sum + line.quantity);

  double get _total => _cart.values.fold(0, (sum, line) => sum + line.total);

  int _qtyForItem(String menuItemId) => _cart.values
      .where((l) => l.menuItemId == menuItemId)
      .fold(0, (s, l) => s + l.quantity);

  bool _hasRequiredOptions(MenuItem item) =>
      item.optionGroups.any((g) => g.required && g.options.any((o) => o.available));

  bool _hasAnyOptions(MenuItem item) =>
      item.optionGroups.any((g) => g.options.any((o) => o.available));

  bool _hasOptionalOnly(MenuItem item) =>
      _hasAnyOptions(item) && !_hasRequiredOptions(item);

  bool _add(MenuItem item, {List<OrderItemOption> selectedOptions = const []}) {
    final repository = context.read<RestaurantRepository>();
    final canAdd = repository.availableAdditionalServings(
      item.id,
      _cart.values.toList(),
    );
    if (canAdd < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No hay ingredientes suficientes para preparar más "${item.name}".',
          ),
        ),
      );
      return false;
    }
    final line = CartLine(
      menuItemId: item.id,
      name: item.name,
      price: item.price,
      quantity: 1,
      emoji: item.emoji,
      imageUrl: item.imageUrl,
      selectedOptions: selectedOptions,
    );
    final key = line.cartKey;
    final current = _cart[key];
    _cart[key] = current == null ? line : current.copyWith(quantity: current.quantity + 1);
    setState(() {});
    return true;
  }

  void _remove(MenuItem item) {
    if (_hasRequiredOptions(item)) {
      _openOptionsDialog(item);
      return;
    }
    final current = _cart[item.id];
    if (current == null) return;
    if (current.quantity <= 1) {
      _cart.remove(item.id);
    } else {
      _cart[item.id] = current.copyWith(quantity: current.quantity - 1);
    }
    setState(() {});
  }

  void _removeCartLine(String key) {
    final current = _cart[key];
    if (current == null) return;
    if (current.quantity <= 1) {
      _cart.remove(key);
    } else {
      _cart[key] = current.copyWith(quantity: current.quantity - 1);
    }
    setState(() {});
  }

  void _onAddTapped(MenuItem item) {
    if (_hasRequiredOptions(item)) {
      _openOptionsDialog(item);
      return;
    }
    _add(item);
  }

  void _showDetail(MenuItem item) {
    if (_hasRequiredOptions(item)) {
      _openOptionsDialog(item);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _MenuItemDetailSheet(
        item: item,
        initialQuantity: _qtyForItem(item.id),
        onAdd: () => _add(item),
        onRemove: () => _remove(item),
        onPickOptions: _hasOptionalOnly(item)
            ? () {
                Navigator.of(context).pop();
                _openOptionsDialog(item);
              }
            : null,
      ),
    );
  }


  Future<void> _openOptionsDialog(MenuItem item) async {
    final groups = item.optionGroups.where((g) => g.options.any((o) => o.available)).toList();
    if (groups.isEmpty) { _add(item); return; }
    final selection = <String, List<String>>{
      for (final g in groups) g.id: List<String>.from(_lastOptionSelection[item.id]?[g.id] ?? const <String>[]),
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) {
        return StatefulBuilder(builder: (context, setSheetState) {
          final addedLines = _cart.values.where((l) => l.menuItemId == item.id).toList();
          bool canAdd() {
            for (final g in groups) {
              final min = g.required ? (g.minSelect < 1 ? 1 : g.minSelect) : g.minSelect;
              if ((selection[g.id] ?? const []).length < min) return false;
            }
            return true;
          }
          void toggle(String groupId, String optionId, int maxSelect) {
            final current = List<String>.from(selection[groupId] ?? const []);
            if (current.contains(optionId)) { current.remove(optionId); }
            else if (maxSelect <= 1) { current..clear()..add(optionId); }
            else { if (current.length >= maxSelect) return; current.add(optionId); }
            setSheetState(() => selection[groupId] = current);
            _lastOptionSelection[item.id] = { for (final g in groups) g.id: List<String>.from(selection[g.id] ?? const []) };
          }
          void addSelected() {
            if (!canAdd()) return;
            final selectedOptions = <OrderItemOption>[];
            for (final g in groups) {
              for (final optionId in (selection[g.id] ?? const [])) {
                for (final opt in g.options) {
                  if (opt.id == optionId) {
                    selectedOptions.add(OrderItemOption(groupId: g.id, groupName: g.name, optionId: opt.id, optionName: opt.name, priceDelta: opt.priceDelta));
                    break;
                  }
                }
              }
            }
            final added = _add(item, selectedOptions: selectedOptions);
            if (added) setSheetState(() {});
          }
          final canAddNow = canAdd();
          const muted = Color(0xFF78716C);
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFD6D3D1), borderRadius: BorderRadius.circular(999)))),
                  const SizedBox(height: 14),
                  Row(children: [
                    Text(item.emoji, style: const TextStyle(fontSize: 28)),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(item.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.ink)),
                      const SizedBox(height: 2),
                      const Text('Elige las opciones y agrega al carrito. Puedes agregar mas de uno.', style: TextStyle(fontSize: 12, color: muted)),
                    ])),
                    IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                  ]),
                  const SizedBox(height: 12),
                  for (final g in groups) ...[
                    Row(children: [
                      Expanded(child: Text(g.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.ink))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: g.required ? const Color(0xFFFFF1E8) : const Color(0xFFF5F5F4), borderRadius: BorderRadius.circular(999)),
                        child: Text(g.required ? (g.maxSelect > 1 ? 'Obligatorio (max. ${g.maxSelect})' : 'Obligatorio') : 'Opcional',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: g.required ? AppTheme.brandDark : muted)),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    ...g.options.where((o) => o.available).map((o) {
                      final selected = (selection[g.id] ?? const []).contains(o.id);
                      return InkWell(
                        onTap: () => toggle(g.id, o.id, g.maxSelect),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            color: selected ? const Color(0xFFFFF1E8) : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: selected ? AppTheme.brand : const Color(0xFFE7E5E4), width: selected ? 1.5 : 1),
                          ),
                          child: Row(children: [
                            Icon(g.maxSelect <= 1 ? (selected ? Icons.radio_button_checked : Icons.radio_button_off) : (selected ? Icons.check_box : Icons.check_box_outline_blank), color: selected ? AppTheme.brand : muted, size: 20),
                            const SizedBox(width: 10),
                            Expanded(child: Text(o.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.ink))),
                            if (o.priceDelta != 0)
                              Text("${o.priceDelta > 0 ? '+ ' : '- '}${formatCop(o.priceDelta.abs())}", style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted)),
                          ]),
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                  ],
                  if (addedLines.isNotEmpty) ...[
                    const Divider(height: 20),
                    const Text('AGREGADOS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: muted, letterSpacing: 0.4)),
                    const SizedBox(height: 8),
                    for (final line in addedLines)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE7E5E4))),
                        child: Row(children: [
                          Expanded(child: Text('${line.quantity}x ${line.selectedOptions.map((o) => o.optionName).join(', ')}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.ink))),
                          Text(formatCop(line.total), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted)),
                          const SizedBox(width: 4),
                          IconButton(onPressed: () { _removeCartLine(line.cartKey); setSheetState(() {}); }, icon: const Icon(Icons.close_rounded, size: 18), style: IconButton.styleFrom(foregroundColor: muted), tooltip: 'Quitar uno'),
                        ]),
                      ),
                  ],
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: Text(addedLines.isNotEmpty ? 'Listo' : 'Cancelar'))),
                    const SizedBox(width: 10),
                    Expanded(child: FilledButton(onPressed: canAddNow ? addSelected : null, child: const Text('Agregar'))),
                  ]),
                ]),
              ),
            ),
          );
        });
      },
    );
  }
  Future<void> _openCheckout() async {
    if (_cart.isEmpty) return;
    final order = await showModalBottomSheet<Order>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.92,
        child: _CheckoutSheet(
          lines: _cart.values.toList(),
          initialTableNumber: widget.initialTableNumber,
          orderToEdit: widget.orderToEdit,
          initialCustomerName: widget.initialCustomerName,
          initialCustomerPhone: widget.initialCustomerPhone,
          initialDeliveryAddress: widget.initialDeliveryAddress,
          initialType: widget.initialType,
        ),
      ),
    );
    if (order == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          widget.orderToEdit != null
              ? 'Pedido ${order.code} actualizado.'
              : order.synced
              ? 'Pedido ${order.code} creado correctamente.'
              : 'Pedido ${order.code} guardado offline. Se sincronizará al volver la conexión.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repository = context.watch<RestaurantRepository>();
    final query = _searchController.text.trim().toLowerCase();
    final availableItems = repository.availableMenuItems;
    final categories = categoriesForOrderMenu(
      repository.categories,
      availableItems,
    );
    final selectedCategory =
        categories.any((category) => category.id == _categoryId)
        ? _categoryId
        : 'all';
    final items = availableItems.where((item) {
      final categoryOk =
          selectedCategory == 'all' || item.categoryId == selectedCategory;
      final searchOk =
          query.isEmpty ||
          item.name.toLowerCase().contains(query) ||
          item.description.toLowerCase().contains(query);
      return categoryOk && searchOk;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.orderToEdit == null ? 'Nuevo pedido' : 'Editar pedido',
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Buscar plato o bebida',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
              ),
            ),
          ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _CategoryChip(
                  label: 'Todo',
                  selected: selectedCategory == 'all',
                  onTap: () => setState(() => _categoryId = 'all'),
                ),
                ...categories.map(
                  (category) => _CategoryChip(
                    label: '${category.emoji} ${category.name}',
                    selected: selectedCategory == category.id,
                    onTap: () => setState(() => _categoryId = category.id),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: EmptyState(
                      icon: Icons.search_off_rounded,
                      title: 'No hay platos disponibles',
                      message: 'Cambia la categoría o la búsqueda.',
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final cols = w >= 1200
                          ? 5
                          : w >= 900
                              ? 4
                              : w >= 600
                                  ? 3
                                  : 2;
                      final ratio = w >= 900 ? 0.82 : 0.78;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: ratio,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final item = items[index];
                          final quantity = _cart.values
                              .where((l) => l.menuItemId == item.id)
                              .fold<int>(0, (sum, l) => sum + l.quantity);
                          return _MenuItemGridCard(
                            item: item,
                            quantity: quantity,
                            onAdd: () => _onAddTapped(item),
                            onRemove: () => _remove(item),
                            onDetail: () => _showDetail(item),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFEDEAE6))),
          ),
          child: Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$_count producto(s)',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFF78716C),
                    ),
                  ),
                  Text(
                    formatCop(_total),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.brandDark,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              FilledButton(
                onPressed: _cart.isEmpty ? null : _openCheckout,
                child: Text(
                  widget.orderToEdit == null ? 'Continuar' : 'Revisar cambios',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({
    required this.lines,
    this.initialTableNumber,
    this.orderToEdit,
    this.initialCustomerName,
    this.initialCustomerPhone,
    this.initialDeliveryAddress,
    this.initialType,
  });

  final List<CartLine> lines;
  final int? initialTableNumber;
  final Order? orderToEdit;
  final String? initialCustomerName;
  final String? initialCustomerPhone;
  final String? initialDeliveryAddress;
  final OrderType? initialType;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _notesController = TextEditingController();
  late OrderType _type;
  late int _tableNumber;
  late int _maxTableCount;
  late List<OrderType> _availableTypes;
  String? _error;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<RestaurantRepository>().settings;
    _maxTableCount = settings.tableCount;
    // «En mesa» va primero para que sea la opción visible y predeterminada
    // cuando el restaurante tiene mesas configuradas.
    const preferredOrder = [
      OrderType.table,
      OrderType.pickup,
      OrderType.delivery,
    ];
    _availableTypes = preferredOrder.where((type) {
      final enabled = settings.deliveryOptions[type.name] ?? true;
      return type != OrderType.table || (_maxTableCount > 0 && enabled);
    }).toList();
    if (_availableTypes.isEmpty) _availableTypes = const [OrderType.delivery];
    final order = widget.orderToEdit;
    if (order != null) {
      _nameController.text = order.customerName;
      _phoneController.text = order.customerPhone;
      _addressController.text = order.deliveryAddress;
      _notesController.text = order.notes;
      _type = order.type;
      _tableNumber = order.tableNumber ?? widget.initialTableNumber ?? 1;
    } else {
      _nameController.text = widget.initialCustomerName ?? '';
      _phoneController.text = widget.initialCustomerPhone ?? '';
      _addressController.text = widget.initialDeliveryAddress ?? '';
      final preferred = widget.initialType ?? OrderType.table;
      _type = _availableTypes.contains(preferred)
          ? preferred
          : _availableTypes.first;
      _tableNumber = widget.initialTableNumber ?? 1;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  double get _total => widget.lines.fold(0, (sum, line) => sum + line.total);

  Future<void> _confirm() async {
    final name = _nameController.text.trim();
    final phone = _phoneController.text.trim();
    final address = _addressController.text.trim();
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (_type != OrderType.table) {
      if (name.length < 2) {
        setState(() => _error = 'Escribe el nombre del cliente.');
        return;
      }
      if (digits.length <= 5) {
        setState(() => _error = 'Escribe un teléfono válido.');
        return;
      }
    } else {
      if (name.isNotEmpty && name.length < 2) {
        setState(() => _error = 'Escribe un nombre válido.');
        return;
      }
      if (phone.isNotEmpty && digits.length <= 5) {
        setState(() => _error = 'Escribe un teléfono válido.');
        return;
      }
    }
    if (_type == OrderType.table) {
      if (_maxTableCount < 1) {
        setState(
          () => _error = 'Este restaurante no tiene mesas configuradas.',
        );
        return;
      }
      if (_tableNumber < 1 || _tableNumber > _maxTableCount) {
        setState(
          () => _error = 'Selecciona una mesa entre 1 y $_maxTableCount.',
        );
        return;
      }
    }
    if (_type == OrderType.delivery && address.length < 5) {
      setState(() => _error = 'Escribe la dirección de entrega.');
      return;
    }
    setState(() {
      _error = null;
      _submitting = true;
    });
    try {
      final repository = context.read<RestaurantRepository>();
      final editing = widget.orderToEdit;
      if (editing != null) {
        final order = await repository.updateOrder(
          orderId: editing.id,
          lines: widget.lines,
          customerName: name,
          customerPhone: phone,
          deliveryAddress: _type == OrderType.delivery ? address : '',
          type: _type,
          tableNumber: _type == OrderType.table ? _tableNumber : null,
          notes: _notesController.text,
        );
        if (!mounted) return;
        Navigator.of(context).pop(order);
        return;
      }
      // Si hay un pedido en preparación para la misma mesa, ofrecer fusionar
      if (_type == OrderType.table) {
        final preparing = repository
            .preparingOrdersForTable(_tableNumber)
            .where((o) => o.id != editing?.id)
            .toList();
        if (preparing.isNotEmpty) {
          final existing = preparing.first;
          final merge = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Pedido en preparación'),
              content: Text(
                'La mesa $_tableNumber ya tiene un pedido en preparación '
                '(${existing.code}). ¿Deseas agregar estos items al pedido existente?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text('Crear nuevo'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Agregar al existente'),
                ),
              ],
            ),
          );
          if (merge == true) {
            await repository.addItemsToOrder(existing.id, widget.lines);
            if (!mounted) return;
            Navigator.of(context).pop(existing);
            return;
          }
        }
      }
      final order = await repository.createOrder(
        lines: widget.lines,
        customerName: name,
        customerPhone: phone,
        deliveryAddress: _type == OrderType.delivery ? address : '',
        type: _type,
        tableNumber: _type == OrderType.table ? _tableNumber : null,
        notes: _notesController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(order);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = widget.orderToEdit != null
            ? 'No se pudo actualizar el pedido. Intenta de nuevo.'
            : 'No se pudo crear el pedido. Intenta de nuevo.';
      });
    }
  }

  void _showTableQr() {
    final repository = context.read<RestaurantRepository>();
    final baseUrl = repository.publicWebUrl.trim();
    if (baseUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Configura WEB_PUBLIC_URL para generar el QR de la mesa.'),
        ),
      );
      return;
    }

    final uri = Uri.parse(baseUrl);
    final qp = Map<String, String>.from(uri.queryParameters);
    qp['mesa'] = '$_tableNumber';
    final qrUrl = uri.replace(queryParameters: qp).toString();

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Mesa $_tableNumber',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE7E5E4)),
                    ),
                    child: QrImageView(
                      data: qrUrl,
                      size: 280,
                      backgroundColor: Colors.white,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: AppTheme.ink,
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: AppTheme.ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Escanea este QR para abrir el menú con esta mesa seleccionada.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Color(0xFF57534E)),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      qrUrl,
                      style: const TextStyle(fontSize: 12, color: AppTheme.ink),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: qrUrl));
                        if (!dialogContext.mounted) return;
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(content: Text('Enlace copiado')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copiar enlace'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFE7E5E4),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.orderToEdit == null
                        ? 'Confirmar pedido'
                        : 'Guardar cambios',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
              children: [
                TextField(
                  controller: _nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del cliente (opcional en mesa)',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Teléfono (opcional en mesa)',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Modalidad',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _availableTypes.map((type) {
                    return ChoiceChip(
                      label: Text(type.label),
                      selected: _type == type,
                      onSelected: (_) => setState(() => _type = type),
                      showCheckmark: false,
                    );
                  }).toList(),
                ),
                if (_type == OrderType.table) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Mesa',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _showTableQr,
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                        label: const Text('Mostrar QR'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: List.generate(_maxTableCount, (index) {
                      final number = index + 1;
                      return ChoiceChip(
                        label: Text('$number'),
                        selected: _tableNumber == number,
                        onSelected: (_) =>
                            setState(() => _tableNumber = number),
                        showCheckmark: false,
                      );
                    }),
                  ),
                ],
                if (_type == OrderType.delivery) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _addressController,
                    textCapitalization: TextCapitalization.sentences,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Dirección de entrega *',
                      hintText: 'Calle, número, barrio, referencia...',
                      prefixIcon: Icon(Icons.location_on_outlined),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                TextField(
                  controller: _notesController,
                  maxLines: 2,
                  maxLength: 300,
                  decoration: const InputDecoration(
                    labelText: 'Notas para la cocina',
                    hintText: 'Sin cebolla, salsa aparte...',
                  ),
                ),
                const SizedBox(height: 4),
                const HelpHint(
                  'Esta pantalla crea un pedido para mesa, recogida o '
                  'domicilio. Ãšsala para elegir platos, cantidades y forma de '
                  'pago. Tip: los ingredientes se descuentan al pasar a '
                  'preparación, no al crear el pedido.',
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.canvas,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFEDEAE6)),
                  ),
                  child: Column(
                    children: [
                      ...widget.lines.map(
                        (line) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${line.quantity} Ã— ${line.name}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF57534E),
                                  ),
                                ),
                              ),
                              Text(
                                formatCop(line.total),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Divider(height: 16),
                      Row(
                        children: [
                          const Text(
                            'Total',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            formatCop(_total),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.brandDark,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.danger,
                    ),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _submitting ? null : _confirm,
                  icon: _submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text(
                    _submitting
                        ? (widget.orderToEdit == null
                              ? 'Creando pedido...'
                              : 'Guardando cambios...')
                        : (widget.orderToEdit == null
                              ? 'Crear pedido'
                              : 'Guardar cambios'),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        labelStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : const Color(0xFF57534E),
        ),
        selectedColor: AppTheme.ink,
        backgroundColor: Colors.white,
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF5F5F4),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: SizedBox(
          width: 31,
          height: 31,
          child: Icon(icon, size: 18, color: AppTheme.ink),
        ),
      ),
    );
  }
}

class _MenuItemGridCard extends StatelessWidget {
  const _MenuItemGridCard({
    required this.item,
    required this.quantity,
    required this.onAdd,
    required this.onRemove,
    required this.onDetail,
  });

  final MenuItem item;
  final int quantity;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final VoidCallback onDetail;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: quantity > 0 ? AppTheme.brand : const Color(0xFFEDEAE6),
          width: quantity > 0 ? 1.5 : 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x081C1917),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onDetail,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(17),
                    ),
                    child: _DetailImage(item: item, emojiFontSize: 44),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        onTap: onDetail,
                        borderRadius: BorderRadius.circular(999),
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(
                            Icons.info_outline_rounded,
                            size: 16,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (quantity > 0)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.brand,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$quantity',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatCop(item.price),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.brandDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (quantity == 0)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonal(
                        onPressed: onAdd,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Agregar'),
                      ),
                    )
                  else
                    Row(
                      children: [
                        _MiniButton(
                          icon: Icons.remove_rounded,
                          onTap: onRemove,
                        ),
                        Expanded(
                          child: Text(
                            '$quantity',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        _MiniButton(icon: Icons.add_rounded, onTap: onAdd),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItemDetailSheet extends StatefulWidget {
  const _MenuItemDetailSheet({
    required this.item,
    required this.initialQuantity,
    required this.onAdd,
    required this.onRemove,
    this.onPickOptions,
  });

  final MenuItem item;
  final int initialQuantity;
  final bool Function() onAdd;
  final void Function() onRemove;
  final VoidCallback? onPickOptions;

  @override
  State<_MenuItemDetailSheet> createState() => _MenuItemDetailSheetState();
}

class _MenuItemDetailSheetState extends State<_MenuItemDetailSheet> {
  late int _qty;

  @override
  void initState() {
    super.initState();
    _qty = widget.initialQuantity;
  }

  Future<void> _openVideo() async {
    final url = Uri.tryParse(widget.item.videoUrl.trim());
    if (url == null) return;
    final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo abrir el video.')),
      );
    }
  }

  void _add() {
    if (widget.onAdd()) setState(() => _qty += 1);
  }

  void _remove() {
    if (_qty <= 0) return;
    widget.onRemove();
    setState(() => _qty -= 1);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final hasVideo = item.videoUrl.trim().isNotEmpty;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      builder: (context, scrollController) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFE7E5E4),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: _DetailImage(item: item, emojiFontSize: 72),
                      ),
                    ),
                    Positioned(
                      left: 12,
                      top: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          item.emoji,
                          style: const TextStyle(fontSize: 18),
                        ),
                      ),
                    ),
                    if (_qty > 0)
                      Positioned(
                        right: 12,
                        top: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.brand,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$_qty en carrito',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        item.name,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.ink,
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.brand.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        formatCop(item.price),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.brandDark,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (item.prepMinutes > 0)
                      _InfoChip(
                        icon: Icons.schedule_rounded,
                        label: '${item.prepMinutes} min',
                      ),
                    if (item.calories > 0)
                      _InfoChip(
                        icon: Icons.local_fire_department_rounded,
                        label: '${item.calories} kcal',
                      ),
                    _InfoChip(
                      icon: Icons.restaurant_menu_rounded,
                      label: item.categorySlug.isEmpty
                          ? 'Menú'
                          : item.categorySlug,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  item.description,
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF57534E),
                    height: 1.55,
                  ),
                ),
                if (item.ingredients.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const _SectionTitle(
                    icon: Icons.eco_rounded,
                    title: 'Ingredientes',
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: item.ingredients
                        .map(
                          (i) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F5F4),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0xFFE7E5E4),
                              ),
                            ),
                            child: Text(
                              i,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF57534E),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                if (item.allergens.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const _SectionTitle(
                    icon: Icons.warning_amber_rounded,
                    title: 'Alérgenos',
                    color: AppTheme.warning,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: item.allergens
                        .map(
                          (a) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.warning.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              a,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                if (hasVideo) ...[
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: _openVideo,
                    icon: const Icon(Icons.play_circle_outline_rounded),
                    label: const Text('Ver video del plato'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
                if (widget.onPickOptions != null) ...[
                  const SizedBox(height: 18),
                  OutlinedButton.icon(
                    onPressed: widget.onPickOptions,
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Elegir opciones'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAFAF9),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFEDEAE6)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Cantidad en pedido',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF78716C),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _qty > 0
                                  ? formatCop(item.price * _qty)
                                  : formatCop(item.price),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _QtyButton(
                        icon: Icons.remove_rounded,
                        onTap: _qty > 0 ? _remove : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          '$_qty',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      _QtyButton(
                        icon: Icons.add_rounded,
                        onTap: _add,
                        filled: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.brand.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.brandDark),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppTheme.brandDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.title,
    this.color = AppTheme.ink,
  });
  final IconData icon;
  final String title;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({
    required this.icon,
    required this.onTap,
    this.filled = false,
  });
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? AppTheme.brand : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: filled ? AppTheme.brand : const Color(0xFFD6D3D1),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            icon,
            color: onTap == null
                ? const Color(0xFFA8A29E)
                : (filled ? Colors.white : AppTheme.ink),
          ),
        ),
      ),
    );
  }
}

class _DetailImage extends StatelessWidget {
  const _DetailImage({required this.item, required this.emojiFontSize});

  final MenuItem item;
  final double emojiFontSize;

  @override
  Widget build(BuildContext context) {
    final url = item.imageUrl.trim();
    Widget fallback() => Container(
      color: const Color(0xFFFFF7ED),
      alignment: Alignment.center,
      child: Text(item.emoji, style: TextStyle(fontSize: emojiFontSize)),
    );
    if (url.isEmpty) return fallback();
    if (url.startsWith('http://') || url.startsWith('https://')) {
      if (kIsWeb) {
        return Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback(),
        );
      }
      return CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => fallback(),
        progressIndicatorBuilder: (context, url, progress) => Container(
          color: const Color(0xFFFFF7ED),
          alignment: Alignment.center,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: progress.progress,
          ),
        ),
      );
    }
    return file_image.fileImage(url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback(),
    );
  }
}
