
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/services/media_upload_service.dart';
import '../../core/models/category.dart';
import '../../core/models/ingredient.dart';
import '../../core/models/menu_item.dart';
import '../../core/models/role.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/common.dart';
import 'categories_admin_screen.dart';
import '../../core/widgets/file_image_stub.dart' if (dart.library.io) '../../core/widgets/file_image_io.dart' as file_image;
import '../inventory/inventory_screen.dart';

class MenuAdminScreen extends StatefulWidget {
  const MenuAdminScreen({super.key, this.showAppBar = false});

  final bool showAppBar;

  @override
  State<MenuAdminScreen> createState() => _MenuAdminScreenState();
}

class _MenuAdminScreenState extends State<MenuAdminScreen> {
  final _searchController = TextEditingController();
  String _categoryId = 'all';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openEditor(
    RestaurantRepository repository, {
    MenuItem? item,
  }) async {
    final draft = await showDialog<_MenuDraft>(
      context: context,
      builder: (_) => _MenuEditorDialog(
        item: item,
        categories: repository.categories,
        ingredients: repository.ingredients,
      ),
    );
    if (draft == null) return;
    final previousImageUrl = item?.imageUrl ?? '';

    if (item == null) {
      final created = await repository.addMenuItem(
        name: draft.name,
        description: draft.description,
        price: draft.price,
        categoryId: draft.categoryId,
      );
      await repository.upsertMenuItem(
        created.copyWith(
          featured: draft.featured,
          imageUrl: draft.imageUrl,
          recipeSteps: draft.recipeSteps,
          recipe: draft.recipe,
          ingredients: draft.ingredients,
          calories: draft.calories,
          prepMinutes: draft.prepMinutes,
          allergens: draft.allergens,
          optionGroups: draft.optionGroups,
        ),
      );
    } else {
      final category = repository.categoryById(draft.categoryId);
      await repository.upsertMenuItem(
        item.copyWith(
          name: draft.name,
          description: draft.description,
          price: draft.price,
          categoryId: draft.categoryId,
          categorySlug: category?.slug ?? item.categorySlug,
          featured: draft.featured,
          imageUrl: draft.imageUrl,
          recipeSteps: draft.recipeSteps,
          recipe: draft.recipe,
          ingredients: draft.ingredients,
          calories: draft.calories,
          prepMinutes: draft.prepMinutes,
          allergens: draft.allergens,
          optionGroups: draft.optionGroups,
        ),
      );
    }
    await _deleteReplacedImage(repository, previousImageUrl, draft.imageUrl);
  }

  /// Borra de Storage la foto que el plato tenía antes de cambiarla. Se ignora
  /// un fallo de red (la imagen vieja queda huérfana pero el plato ya guardó la
  /// nueva) y cualquier URL que no pertenezca a este bucket.
  Future<void> _deleteReplacedImage(
    RestaurantRepository repository,
    String previousUrl,
    String newUrl,
  ) async {
    if (previousUrl.isEmpty ||
        previousUrl == newUrl ||
        MediaUploadService.objectPath(previousUrl).isEmpty) {
      return;
    }
    try {
      await MediaUploadService(
        authService: repository.authServiceForMedia,
      ).deleteUrl(previousUrl);
    } catch (_) {
      // La limpieza es secundaria: nunca debe fallar el guardado del plato.
    }
  }

  /// Explica por qué el plato no se puede activar y ofrece ir a Inventario.
  Future<void> _explainOutOfStock(
    RestaurantRepository repository,
    MenuItem item,
  ) async {
    final shortages = repository.outOfStockIngredientsFor(item);
    final goToIngredients = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.inventory_2_outlined, color: AppTheme.danger),
        title: const Text('No se puede poner disponible'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '"${item.name}" no tiene ingredientes suficientes para preparar '
                'una porción.',
                style: const TextStyle(fontSize: 13, color: AppTheme.ink),
              ),
              const SizedBox(height: 12),
              const Text(
                'Ingredientes faltantes',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.danger,
                ),
              ),
              const SizedBox(height: 6),
              ...shortages.map(
                (shortage) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 18,
                        color: AppTheme.danger,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${shortage.ingredient.name}: hay '
                          '${shortage.ingredient.stockLabel}, se necesitan '
                          '${_formatAmount(shortage.required)} '
                          '${shortage.ingredient.unit.symbol}.',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ir a ingredientes'),
          ),
        ],
      ),
    );
    if (goToIngredients != true || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const InventoryScreen(showAppBar: true),
      ),
    );
  }

  static String _formatAmount(double value) => value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final repository = context.watch<RestaurantRepository>();
    final role = repository.role ?? UserRole.admin;
    final canEdit = role.canManageMenu;
    final query = _searchController.text.trim().toLowerCase();
    final items = repository.menuItems.where((item) {
      final categoryOk = _categoryId == 'all' || item.categoryId == _categoryId;
      final searchOk =
          query.isEmpty ||
          item.name.toLowerCase().contains(query) ||
          item.description.toLowerCase().contains(query);
      return categoryOk && searchOk;
    }).toList();
    final available = repository.menuItems
        .where((item) => item.isAvailable)
        .length;

    return Scaffold(
      appBar: widget.showAppBar
          ? AppBar(
              title: const Text('Menú'),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            )
          : null,
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: () => _openEditor(repository),
              backgroundColor: AppTheme.brand,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nuevo plato'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: HelpHint(
              canEdit
                  ? 'Esta pantalla administra el catálogo de platos y '
                        'categorías de la web. Úsala para crear, editar, '
                        'destacar y borrar platos. Tip: toca un plato y usa '
                        '«Eliminar plato» al final del editor.'
                  : 'Esta pantalla muestra el catálogo de platos. Úsala para '
                        'consultar precios y recetas. Tip: los cambios '
                        'requieren permisos de administrador.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Buscar en el menú',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const CategoriesAdminScreen()),
                    );
                  },
                  icon: const Icon(Icons.category_outlined, size: 18),
                  label: const Text('Categorías'),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _MenuChip(
                  label: 'Todo',
                  selected: _categoryId == 'all',
                  onTap: () => setState(() => _categoryId = 'all'),
                ),
                ...repository.categories.map(
                  (category) => _MenuChip(
                    label: '${category.emoji} ${category.name}',
                    selected: _categoryId == category.id,
                    onTap: () => setState(() => _categoryId = category.id),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              children: [
                Text(
                  '${items.length} productos',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF78716C),
                  ),
                ),
                const Spacer(),
                Text(
                  '$available disponibles',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.success,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: repository.refreshMenu,
              child: items.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      children: const [
                        EmptyState(
                          icon: Icons.restaurant_menu_outlined,
                          title: 'No hay productos con este filtro',
                          message: 'Cambia la categoría o la búsqueda.',
                        ),
                      ],
                    )
                  : LayoutBuilder(
                      builder: (context, constraints) {
                        final wide = constraints.maxWidth >= 900;
                        final tileWidth = wide
                            ? ((constraints.maxWidth - 32 - 12) / 2)
                                .clamp(320.0, 560.0)
                            : constraints.maxWidth - 32;

                        Widget buildTile(MenuItem item) {
                          final category =
                              repository.categoryById(item.categoryId);
                          final outByIngredients = repository
                              .isMenuItemOutOfStockByIngredients(item);
                          final effectivelyAvailable = repository
                              .isMenuItemEffectivelyAvailable(item);
                          final statusColor = effectivelyAvailable
                              ? AppTheme.success
                              : AppTheme.danger;
                          final statusLabel =
                              outByIngredients && !item.manualUnavailable
                                  ? 'Agotado (sin ingredientes)'
                                  : item.status.label;
                          final tile = InkWell(
                            onTap: canEdit
                                ? () => _openEditor(repository, item: item)
                                : null,
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFFEDEAE6),
                                ),
                              ),
                              child: Row(
                                children: [
                                  MenuItemImage(
                                    imageUrl: item.imageUrl,
                                    emoji: item.emoji,
                                    size: 46,
                                    borderRadius: 12,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.ink,
                                          ),
                                        ),
                                        Text(
                                          '${category?.name ?? 'Sin categoría'} · ${formatCop(item.price)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: Color(0xFF78716C),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        StatusPill(
                                          label: statusLabel,
                                          color: statusColor,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (canEdit) ...[
                                    IconButton(
                                      tooltip: item.featured
                                          ? 'Quitar de favoritos de la web'
                                          : 'Mostrar en favoritos de la web',
                                      color: item.featured
                                          ? const Color(0xFFF59E0B)
                                          : const Color(0xFFA8A29E),
                                      icon: Icon(
                                        item.featured
                                            ? Icons.star_rounded
                                            : Icons.star_border_rounded,
                                      ),
                                      onPressed: () =>
                                          repository.toggleFavorite(item.id),
                                    ),
                                    Switch.adaptive(
                                      value: effectivelyAvailable,
                                      onChanged: (value) {
                                        if (value && outByIngredients) {
                                          _explainOutOfStock(repository, item);
                                          return;
                                        }
                                        repository.toggleAvailability(item.id);
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                          return wide
                              ? SizedBox(width: tileWidth, child: tile)
                              : Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: tile,
                                );
                        }

                        if (wide) {
                          return SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                            child: Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              children: [for (final item in items) buildTile(item)],
                            ),
                          );
                        }
                        return ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                          itemCount: items.length,
                          itemBuilder: (context, index) => buildTile(items[index]),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuChip extends StatelessWidget {
  const _MenuChip({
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

class _MenuDraft {
  const _MenuDraft({
    required this.name,
    required this.description,
    required this.price,
    required this.categoryId,
    required this.featured,
    required this.imageUrl,
    required this.recipeSteps,
    required this.recipe,
    required this.ingredients,
    required this.calories,
    required this.prepMinutes,
    required this.allergens,
    required this.optionGroups,
  });

  final String name;
  final String description;
  final double price;
  final String categoryId;
  final bool featured;
  final String imageUrl;
  final String recipeSteps;
  final List<RecipeIngredient> recipe;
  final List<String> ingredients;
  final int calories;
  final int prepMinutes;
  final List<String> allergens;
  final List<MenuOptionGroup> optionGroups;
}

class _MenuEditorDialog extends StatefulWidget {
  const _MenuEditorDialog({
    required this.item,
    required this.categories,
    required this.ingredients,
  });

  final MenuItem? item;
  final List<Category> categories;
  final List<Ingredient> ingredients;

  @override
  State<_MenuEditorDialog> createState() => _MenuEditorDialogState();
}

class _OptionDraft {
  _OptionDraft({
    String? id,
    String name = '',
    String priceDelta = '',
    this.available = true,
  })  : id = id ?? _newId(),
        name = TextEditingController(text: name),
        priceDelta = TextEditingController(text: priceDelta);

  final String id;
  final TextEditingController name;
  final TextEditingController priceDelta;
  bool available;

  void dispose() {
    name.dispose();
    priceDelta.dispose();
  }
}

class _OptionGroupDraft {
  _OptionGroupDraft({
    String? id,
    String name = '',
    this.required = true,
    this.maxSelect = 1,
    List<_OptionDraft>? options,
  })  : id = id ?? _newId(),
        name = TextEditingController(text: name),
        options = options ?? [_OptionDraft()];

  final String id;
  final TextEditingController name;
  bool required;
  int maxSelect;
  final List<_OptionDraft> options;

  void dispose() {
    name.dispose();
    for (final o in options) {
      o.dispose();
    }
  }
}

String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

class _MenuEditorDialogState extends State<_MenuEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _price;
  late final TextEditingController _imageUrl;
  late final TextEditingController _recipeSteps;
  late final TextEditingController _calories;
  late final TextEditingController _prepMinutes;
  late final TextEditingController _allergens;
  late String _categoryId;
  late bool _featured;
  late List<Ingredient> _ingredients;
  late List<RecipeIngredient> _recipe;
  late List<_OptionGroupDraft> _optionGroups;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.item?.name ?? '');
    _description = TextEditingController(text: widget.item?.description ?? '');
    _price = TextEditingController(
      text: widget.item == null ? '' : _formatPrice(widget.item!.price),
    );
    _imageUrl = TextEditingController(text: widget.item?.imageUrl ?? '');
    _recipeSteps = TextEditingController(text: widget.item?.recipeSteps ?? '');
    _calories = TextEditingController(
      text: widget.item == null || widget.item!.calories <= 0
          ? ''
          : widget.item!.calories.toString(),
    );
    _prepMinutes = TextEditingController(
      text: widget.item == null || widget.item!.prepMinutes <= 0
          ? ''
          : widget.item!.prepMinutes.toString(),
    );
    _allergens = TextEditingController(
      text: widget.item?.allergens.join(', ') ?? '',
    );
    _categoryId =
        widget.item?.categoryId ??
        (widget.categories.isEmpty ? '' : widget.categories.first.id);
    _featured = widget.item?.featured ?? false;
    _ingredients = List<Ingredient>.from(widget.ingredients);
    _recipe = List<RecipeIngredient>.from(widget.item?.recipe ?? const []);
    _optionGroups = (widget.item?.optionGroups ?? const [])
        .map(
          (g) => _OptionGroupDraft(
            id: g.id,
            name: g.name,
            required: g.required,
            maxSelect: g.maxSelect < 1 ? 1 : g.maxSelect,
            options: g.options
                .map(
                  (o) => _OptionDraft(
                    id: o.id,
                    name: o.name,
                    priceDelta: o.priceDelta == 0 ? '' : _formatPrice(o.priceDelta),
                    available: o.available,
                  ),
                )
                .toList(),
          ),
        )
        .toList();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _price.dispose();
    _imageUrl.dispose();
    _recipeSteps.dispose();
    _calories.dispose();
    _prepMinutes.dispose();
    _allergens.dispose();
    for (final g in _optionGroups) {
      g.dispose();
    }
    super.dispose();
  }

  String _ingredientName(String id) {
    final matches = _ingredients.where((item) => item.id == id);
    return matches.isEmpty ? id : matches.first.name;
  }

  double _recipeLineCost(RecipeIngredient line) {
    final match = _ingredients.where((item) => item.id == line.ingredientId);
    if (match.isEmpty) return 0;
    final cost = match.first.cost;
    return (cost <= 0 ? 0 : cost) * line.quantity;
  }

  Future<void> _addRecipeLine() async {
    final result = await showDialog<_RecipeLineDraft>(
      context: context,
      builder: (_) => _RecipeLineDialog(ingredients: _ingredients),
    );
    if (result == null) return;
    setState(() {
      if (result.createdIngredient != null) {
        _ingredients = [..._ingredients, result.createdIngredient!];
      }
      _recipe = [..._recipe, result.toRecipe()];
    });
  }

  void _removeRecipeLine(int index) {
    setState(() {
      _recipe = [..._recipe]..removeAt(index);
    });
  }

  /// Borrado definitivo: el repositorio guarda un tombstone local y envía el
  /// DELETE al backend, para que el plato no reaparezca al sondear el catálogo.
  Future<void> _confirmDelete() async {
    final item = widget.item;
    if (item == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.danger),
        title: const Text('Eliminar plato'),
        content: Text(
          '¿Eliminar "${item.name}" del menú? También desaparecerá de la web.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final repository = context.read<RestaurantRepository>();
    await repository.deleteMenuItem(item.id);
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('"${item.name}" se eliminó del menú.')),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      // Imagen economica: buena calidad visual para web/app con menor peso.
      final file = await picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1600,
        maxHeight: 1600,
        preferredCameraDevice: source == ImageSource.camera
            ? CameraDevice.rear
            : CameraDevice.front,
      );
      if (file == null) return;
      final url = await _uploadMedia(file, isVideo: false);
      if (!mounted) return;
      setState(() => _imageUrl.text = url);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cargar la imagen: $e')),
      );
    }
  }


  Future<String> _uploadMedia(XFile file, {required bool isVideo}) async {
    final repository = context.read<RestaurantRepository>();
    final service = MediaUploadService(
      authService: repository.authServiceForMedia,
    );
    final bytes = await file.readAsBytes();
    final extFromName = p.extension(file.name).replaceFirst('.', '').toLowerCase();
    final extFromPath = p.extension(file.path).replaceFirst('.', '').toLowerCase();
    final ext = extFromName.isNotEmpty ? extFromName : extFromPath;
    final safeExt = ext.isEmpty ? (isVideo ? 'mp4' : 'jpg') : ext;
    final kind = isVideo ? 'videos' : 'images';
    final name =
        'tenants/${repository.tenantId}/menu/$kind/${DateTime.now().millisecondsSinceEpoch}.$safeExt';
    return service.uploadFile(
      filePath: file.name.isNotEmpty ? file.name : file.path,
      objectName: name,
      maxBytes: isVideo ? 30 * 1024 * 1024 : 6 * 1024 * 1024,
      allowedMimeTypes: isVideo
          ? MediaUploadService.allowedVideoMimeTypes
          : MediaUploadService.allowedImageMimeTypes,
      bytes: bytes,
    );
  }

  double? _parseDecimal(String raw) {
    var text = raw.trim().replaceAll(' ', '');
    if (text.isEmpty) return null;
    final hasComma = text.contains(',');
    final hasDot = text.contains('.');
    if (hasComma && hasDot) {
      final lastComma = text.lastIndexOf(',');
      final lastDot = text.lastIndexOf('.');
      if (lastComma > lastDot) {
        text = text.replaceAll('.', '').replaceAll(',', '.');
      } else {
        text = text.replaceAll(',', '');
      }
    } else if (hasComma) {
      text = text.replaceAll(',', '.');
    }
    return double.tryParse(text);
  }

  String _formatPrice(double value) {
    if (value % 1 == 0) return value.toStringAsFixed(0);
    var t = value.toStringAsFixed(2);
    t = t.replaceAll(RegExp(r'0+$'), '');
    t = t.replaceAll(RegExp(r'\.$'), '');
    return t;
  }

  void _save() {
    final name = _name.text.trim();
    final price = _parseDecimal(_price.text);
    if (name.length < 2) {
      setState(() => _error = 'Escribe el nombre del producto.');
      return;
    }
    if (price == null || price <= 0) {
      setState(() => _error = 'Escribe un precio válido.');
      return;
    }
    if (_categoryId.isEmpty) {
      setState(() => _error = 'Selecciona una categoría.');
      return;
    }
    final ingredientNames = _recipe
        .map((line) => _ingredientName(line.ingredientId))
        .toList();
    final calories = int.tryParse(_calories.text.trim()) ?? 0;
    final prepMinutes = int.tryParse(_prepMinutes.text.trim()) ?? 0;
    final allergens = _allergens.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final optionGroups = <MenuOptionGroup>[];
    for (final g in _optionGroups) {
      final gName = g.name.text.trim();
      final options = <MenuOption>[];
      for (final o in g.options) {
        final oName = o.name.text.trim();
        if (oName.isEmpty) continue;
        options.add(
          MenuOption(
            id: o.id,
            name: oName,
            priceDelta: _parseDecimal(o.priceDelta.text) ?? 0,
            available: o.available,
          ),
        );
      }
      if (gName.isEmpty && options.isEmpty) continue;
      if (gName.isEmpty || options.isEmpty) {
        setState(() => _error =
            'Completa el nombre y al menos una opción en cada grupo de variantes.');
        return;
      }
      final maxSelect = g.maxSelect < 1 ? 1 : g.maxSelect;
      optionGroups.add(
        MenuOptionGroup(
          id: g.id,
          name: gName,
          required: g.required,
          minSelect: g.required ? 1 : 0,
          maxSelect: maxSelect > options.length ? options.length : maxSelect,
          options: options,
        ),
      );
    }

    Navigator.of(context).pop(
      _MenuDraft(
        name: name,
        description: _description.text.trim(),
        price: price,
        categoryId: _categoryId,
        featured: _featured,
        imageUrl: _imageUrl.text.trim(),
        recipeSteps: _recipeSteps.text.trim(),
        recipe: _recipe,
        ingredients: ingredientNames.isEmpty
            ? (widget.item?.ingredients ?? const [])
            : ingredientNames,
        calories: calories < 0 ? 0 : calories,
        prepMinutes: prepMinutes < 0 ? 0 : prepMinutes,
        allergens: allergens,
        optionGroups: optionGroups,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.item == null;
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      constraints: const BoxConstraints(maxWidth: 680),
      titlePadding: EdgeInsets.zero,
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      title: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppTheme.brand.withValues(alpha: 0.14),
              AppTheme.brand.withValues(alpha: 0.03),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppTheme.brand,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isNew ? Icons.add_rounded : Icons.edit_rounded,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isNew ? 'Nuevo producto' : 'Editar producto',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isNew
                        ? 'Agrega un plato al menú'
                        : 'Actualiza la información del plato',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF78716C),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nombre *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _description,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Descripción'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Precio *',
                hintText: '0,00',
                prefixText: '\$ ',
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _addRecipeLine,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppTheme.brand.withValues(alpha: 0.16),
                          AppTheme.brand.withValues(alpha: 0.05),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppTheme.brand.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: AppTheme.brand,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.restaurant_menu_outlined,
                            size: 20,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Ingredientes por porción',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _recipe.isEmpty
                                    ? 'Toca para definir la receta'
                                    : '${_recipe.length} ingrediente(s) en la receta',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF78716C),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward_rounded,
                          color: AppTheme.brand,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8, bottom: 6),
              child: HelpHint(
                'Esta receta define qué ingredientes consume cada plato. '
                'Úsala para mantener el inventario exacto. Tip: el stock baja '
                'al pasar el pedido a preparación.',
              ),
            ),
            if (_recipe.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Sin receta estructurada.',
                  style: TextStyle(fontSize: 11, color: Color(0xFFA8A29E)),
                ),
              )
            else
              Builder(
                builder: (context) {
                  final currency = context
                      .read<RestaurantRepository>()
                      .settings
                      .currency;
                  final totalCost = _recipe.fold<double>(
                    0,
                    (sum, line) => sum + _recipeLineCost(line),
                  );
                  return Column(
                    children: [
                      ...List.generate(_recipe.length, (index) {
                        final line = _recipe[index];
                        final lineCost = _recipeLineCost(line);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${_ingredientName(line.ingredientId)} · '
                                  '${line.quantity}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Text(
                                  formatMoney(lineCost, currency: currency),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF78716C),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                ),
                                onPressed: () => _removeRecipeLine(index),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFEDEAE6)),
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Costo total ingredientes',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.ink,
                                ),
                              ),
                            ),
                            Text(
                              formatMoney(totalCost, currency: currency),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.brandDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _calories,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Calorías',
                      helperText: 'kcal (opcional)',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _prepMinutes,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Prep. (min)',
                      helperText: 'minutos (opcional)',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _allergens,
              decoration: const InputDecoration(
                labelText: 'Alérgenos',
                hintText: 'Ej.: Gluten, Lácteos',
                helperText: 'Separados por coma. Vacío = no mostrar en web.',
              ),
            ),
            const SizedBox(height: 10),
            _MediaPicker(
              label: 'Foto del plato',
              path: _imageUrl.text,
              icon: Icons.photo_camera_outlined,
              onPick: () => _pickImage(ImageSource.gallery),
              onTakePhoto: () => _pickImage(ImageSource.camera),
              onClear: () => setState(() => _imageUrl.text = ''),
            ),

            const SizedBox(height: 14),
            const Text(
              'Categoría',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: widget.categories.map((category) {
                return ChoiceChip(
                  label: Text('${category.emoji} ${category.name}'),
                  selected: _categoryId == category.id,
                  onSelected: (_) => setState(() => _categoryId = category.id),
                  showCheckmark: false,
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              value: _featured,
              onChanged: (value) => setState(() => _featured = value),
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                _featured ? Icons.star_rounded : Icons.star_border_rounded,
                color: _featured ? AppTheme.warning : const Color(0xFFA8A29E),
              ),
              title: const Text(
                'Favorito',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.ink,
                ),
              ),
              subtitle: const Text(
                'Se muestra en el carrusel de la web',
                style: TextStyle(fontSize: 10.5),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: HelpHint(
                'Actívalo para destacar este plato en el menú web. Tip: también '
                'puedes cambiarlo con la estrella del catálogo.',
              ),
            ),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Opciones / variantes',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.ink,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _optionGroups.add(_OptionGroupDraft())),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Agregar grupo'),
                ),
              ],
            ),
            const Text(
              'Ej.: grupo "Sabor" con opciones Pepsi, Cola, Naranja. El cliente elige al pedir.',
              style: TextStyle(fontSize: 10.5, color: Color(0xFF78716C)),
            ),
            const SizedBox(height: 8),
            for (var gi = 0; gi < _optionGroups.length; gi++) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAFAF9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE7E5E4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _optionGroups[gi].name,
                            decoration: const InputDecoration(
                              labelText: 'Nombre del grupo',
                              hintText: 'Ej.: Sabor',
                              isDense: true,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Eliminar grupo',
                          onPressed: () => setState(() {
                            _optionGroups.removeAt(gi);
                          }),
                          icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.danger),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilterChip(
                          label: const Text('Obligatorio'),
                          selected: _optionGroups[gi].required,
                          onSelected: (v) => setState(() => _optionGroups[gi].required = v),
                          showCheckmark: false,
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('M?x. opciones: ', style: TextStyle(fontSize: 11, color: Color(0xFF57534E))),
                            DropdownButton<int>(
                              value: _optionGroups[gi].maxSelect.clamp(1, 20),
                              isDense: true,
                              underline: const SizedBox.shrink(),
                              items: [for (var n = 1; n <= 10; n++) DropdownMenuItem(value: n, child: Text('$n'))],
                              onChanged: (v) => setState(() => _optionGroups[gi].maxSelect = v ?? 1),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text('Opciones', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppTheme.ink)),
                    const SizedBox(height: 4),
                    for (var oi = 0; oi < _optionGroups[gi].options.length; oi++) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: _optionGroups[gi].options[oi].name,
                                decoration: const InputDecoration(
                                  labelText: 'Opci?n',
                                  hintText: 'Ej.: Pepsi',
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _optionGroups[gi].options[oi].priceDelta,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                                decoration: const InputDecoration(
                                  labelText: '+ precio',
                                  hintText: '0',
                                  isDense: true,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _optionGroups[gi].options[oi].available ? 'Disponible (toca para ocultar)' : 'Oculta',
                              onPressed: () => setState(() => _optionGroups[gi].options[oi].available = !_optionGroups[gi].options[oi].available),
                              icon: Icon(
                                _optionGroups[gi].options[oi].available ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                                size: 18,
                                color: _optionGroups[gi].options[oi].available ? AppTheme.success : const Color(0xFFA8A29E),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Quitar opci?n',
                              onPressed: _optionGroups[gi].options.length <= 1
                                  ? null
                                  : () => setState(() {
                                        _optionGroups[gi].options.removeAt(oi);
                                      }),
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _optionGroups[gi].options.add(_OptionDraft())),
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Agregar opci?n'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            const Text(
              'Receta y preparación (Visto solo por cocina)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.ink,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _recipeSteps,
              maxLines: 4,
              decoration: const InputDecoration(hintText: '1. ...\n2. ...'),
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
            if (!isNew) ...[
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.danger,
                    side: const BorderSide(color: AppTheme.danger),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Eliminar plato'),
                  onPressed: _confirmDelete,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }
}

class _RecipeLineDraft {
  const _RecipeLineDraft({
    required this.ingredientId,
    required this.quantity,
    this.createdIngredient,
  });

  final String ingredientId;
  final double quantity;

  /// Ingrediente creado desde este diálogo, para que el editor pueda mostrar
  /// su nombre aunque la lista original estuviera desactualizada.
  final Ingredient? createdIngredient;

  RecipeIngredient toRecipe() =>
      RecipeIngredient(ingredientId: ingredientId, quantity: quantity);
}

class _RecipeLineDialog extends StatefulWidget {
  const _RecipeLineDialog({required this.ingredients});

  final List<Ingredient> ingredients;

  @override
  State<_RecipeLineDialog> createState() => _RecipeLineDialogState();
}

class _RecipeLineDialogState extends State<_RecipeLineDialog> {
  late List<Ingredient> _ingredients;
  String? _ingredientId;
  final _quantityController = TextEditingController(text: '1');
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _ingredients = List<Ingredient>.from(widget.ingredients);
    if (_ingredients.isNotEmpty) _ingredientId = _ingredients.first.id;
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  Future<void> _createIngredient() async {
    setState(() => _creating = true);
    Ingredient? created;
    try {
      final draft = await showDialog<IngredientDraft>(
        context: context,
        builder: (_) => const IngredientEditorDialog(),
      );
      if (draft != null && mounted) {
        final repository = context.read<RestaurantRepository>();
        created = await repository.addIngredient(
          name: draft.name,
          unit: draft.unit,
          stock: draft.stock,
          minStock: draft.minStock,
          cost: draft.cost,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo crear el ingrediente: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
    final newIngredient = created;
    if (newIngredient == null || !mounted) return;
    setState(() {
      _ingredients = [..._ingredients, newIngredient];
      _ingredientId = newIngredient.id;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"${newIngredient.name}" se agregó al inventario.'),
      ),
    );
  }

  /// La etiqueta usa la unidad configurada en el inventario para que la
  /// cantidad de la receta se interprete en gramos, mililitros, unidades, etc.
  String _quantityLabel() {
    final ingredient = _ingredients.where((item) => item.id == _ingredientId);
    if (ingredient.isEmpty) return 'Cantidad por porción';
    final unit = ingredient.first.unit.label;
    return '${unit[0].toUpperCase()}${unit.substring(1)} por porción';
  }

  void _confirm() {
    final ingredientId = _ingredientId;
    if (ingredientId == null) return;
    final quantity = double.tryParse(
      _quantityController.text.replaceAll(',', '.').trim(),
    );
    if (quantity == null || quantity <= 0) return;
    final created = _ingredients.where(
      (ingredient) => !widget.ingredients.any((old) => old.id == ingredient.id),
    );
    Navigator.of(context).pop(
      _RecipeLineDraft(
        ingredientId: ingredientId,
        quantity: quantity,
        createdIngredient: created.isEmpty ? null : created.first,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Agregar ingrediente a la receta'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: HelpHint(
                'Aquí se indica cuánto consume una porción. Úsalo para calibrar '
                'el inventario. Tip: el stock baja al pasar a preparación.',
              ),
            ),
            if (_ingredients.isEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFED7AA)),
                ),
                child: const Text(
                  'Todavía no hay ingredientes en el inventario. Crea uno para '
                  'poder agregarlo a la receta.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF9A3412)),
                ),
              )
            else
              DropdownButtonFormField<String>(
                initialValue: _ingredientId,
                decoration: const InputDecoration(labelText: 'Ingrediente'),
                items: _ingredients
                    .map(
                      (ingredient) => DropdownMenuItem<String>(
                        value: ingredient.id,
                        child: Text(ingredient.name),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _ingredientId = value);
                },
              ),
            const SizedBox(height: 10),
            TextField(
              controller: _quantityController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: _quantityLabel()),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _creating ? null : _createIngredient,
                icon: const Icon(Icons.add_circle_outline, size: 18),
                label: const Text('Crear ingrediente'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _ingredientId == null ? null : _confirm,
          child: const Text('Agregar'),
        ),
      ],
    );
  }
}

class _MediaPicker extends StatelessWidget {
  const _MediaPicker({
    required this.label,
    required this.path,
    required this.icon,
    required this.onPick,
    required this.onClear,
    this.onTakePhoto,
  });

  final String label;
  final String path;
  final IconData icon;
  final VoidCallback onPick;
  final VoidCallback onClear;
  final VoidCallback? onTakePhoto;

  bool get _isImage {
    final lower = path.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp');
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEDEAE6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppTheme.brandDark),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
              ),
              if (path.isNotEmpty)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: onClear,
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (path.isEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.photo_library_outlined, size: 16),
                  label: const Text('Elegir de la galería'),
                ),
                if (onTakePhoto != null)
                  OutlinedButton.icon(
                    onPressed: onTakePhoto,
                    icon: const Icon(Icons.photo_camera_outlined, size: 16),
                    label: const Text('Tomar foto'),
                  ),
              ],
            )
          else ...[
            if (_isImage && path.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: file_image.fileImage(
                  path,
                  height: 120,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              )
            else
              Container(
                height: 48,
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F4),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  path.split(RegExp(r'[\\/]')).last,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                TextButton.icon(
                  onPressed: onPick,
                  icon: const Icon(Icons.photo_library_outlined, size: 16),
                  label: const Text('Cambiar desde galería'),
                ),
                if (onTakePhoto != null)
                  TextButton.icon(
                    onPressed: onTakePhoto,
                    icon: const Icon(Icons.photo_camera_outlined, size: 16),
                    label: const Text('Tomar foto'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
