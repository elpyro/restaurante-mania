import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/models/category.dart';
import '../../core/theme/app_theme.dart';

class CategoriesAdminScreen extends StatelessWidget {
  const CategoriesAdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<RestaurantRepository>();
    final categories = [...repo.categories]..sort((a, b) => a.order.compareTo(b.order));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Categorías'),
        actions: [
          IconButton(
            tooltip: 'Nueva categoría',
            onPressed: () => _openEditor(context, null),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: categories.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.category_outlined, size: 48, color: Color(0xFFA8A29E)),
                    const SizedBox(height: 12),
                    const Text('No hay categorías', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    const Text('Crea una categoría para organizar el menú.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF78716C))),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => _openEditor(context, null),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Crear categoría'),
                    ),
                  ],
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final crossAxisCount = constraints.maxWidth >= 900 ? 3 : 1;
                final itemWidth = crossAxisCount == 1
                    ? constraints.maxWidth - 32
                    : (constraints.maxWidth - 32 - (12 * (crossAxisCount - 1))) / crossAxisCount;
                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: 88,
                  ),
                  itemCount: categories.length,
                  itemBuilder: (context, index) {
                    final category = categories[index];
                    return DragTarget<String>(
                      onWillAcceptWithDetails: (details) => details.data != category.id,
                      onAcceptWithDetails: (details) async {
                        final from = categories.indexWhere((c) => c.id == details.data);
                        final to = categories.indexWhere((c) => c.id == category.id);
                        if (from < 0 || to < 0 || from == to) return;
                        final list = [...categories];
                        final item = list.removeAt(from);
                        list.insert(to, item);
                        await context.read<RestaurantRepository>().reorderCategories(list);
                      },
                      builder: (context, candidate, rejected) {
                        final isTarget = candidate.isNotEmpty;
                        final card = AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: isTarget ? Border.all(color: AppTheme.brand, width: 2) : null,
                          ),
                          child: _CategoryCard(
                            category: category,
                            onEdit: () => _openEditor(context, category),
                            onDelete: () => _confirmDelete(context, category),
                          ),
                        );
                        return Draggable<String>(
                          data: category.id,
                          feedback: Material(
                            color: Colors.transparent,
                            child: SizedBox(
                              width: itemWidth,
                              height: 88,
                              child: Opacity(
                                opacity: 0.92,
                                child: _CategoryCard(
                                  category: category,
                                  onEdit: () {},
                                  onDelete: () {},
                                  dragging: true,
                                ),
                              ),
                            ),
                          ),
                          childWhenDragging: Opacity(opacity: 0.35, child: card),
                          child: card,
                        );
                      },
                    );
                  },
                );
              },
            ),
      floatingActionButton: categories.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEditor(context, null),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Categoría'),
            ),
    );
  }

  Future<void> _openEditor(BuildContext context, Category? category) async {
    final nameController = TextEditingController(text: category?.name ?? '');
    final emojiController = TextEditingController(text: category?.emoji ?? '🍽️');
    final descriptionController = TextEditingController(text: category?.description ?? '');
    final orderController = TextEditingController(text: (category?.order ?? (context.read<RestaurantRepository>().categories.length + 1)).toString());
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(category == null ? 'Nueva categoría' : 'Editar categoría'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(labelText: 'Nombre *', hintText: 'Ej. Bebidas'),
                    textCapitalization: TextCapitalization.sentences,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Escribe un nombre' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: emojiController,
                    decoration: const InputDecoration(labelText: 'Emoji', hintText: '🍹'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descriptionController,
                    decoration: const InputDecoration(labelText: 'Descripción (opcional)'),
                    textCapitalization: TextCapitalization.sentences,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: orderController,
                    decoration: const InputDecoration(labelText: 'Orden'),
                    keyboardType: TextInputType.number,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() != true) return;
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    );

    if (saved != true || !context.mounted) return;
    final repo = context.read<RestaurantRepository>();
    final order = int.tryParse(orderController.text.trim()) ?? (category?.order ?? (repo.categories.length + 1));
    final name = nameController.text.trim();
    await repo.saveCategory(Category(
      id: category?.id ?? '',
      name: name,
      slug: category?.slug ?? _slugify(name),
      description: descriptionController.text.trim(),
      order: order,
      emoji: emojiController.text.trim().isEmpty ? '🍽️' : emojiController.text.trim(),
    ));
  }

  Future<void> _confirmDelete(BuildContext context, Category category) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar categoría'),
        content: Text('¿Eliminar "${category.name}"? Los platos que la usan no se borran, pero quedarán sin esa categoría.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await context.read<RestaurantRepository>().deleteCategory(category.id);
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.onEdit,
    required this.onDelete,
    this.dragging = false,
  });

  final Category category;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool dragging;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dragging ? AppTheme.brand : const Color(0xFFEDEAE6)),
        boxShadow: const [
          BoxShadow(color: Color(0x081C1917), blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.drag_indicator_rounded, color: Color(0xFFA8A29E), size: 20),
            const SizedBox(width: 8),
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1E8),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                category.emoji.isEmpty ? '🍽️' : category.emoji,
                style: const TextStyle(fontSize: 22),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                category.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.ink),
              ),
            ),
            IconButton(
              tooltip: 'Editar',
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined),
              visualDensity: VisualDensity.compact,
            ),
            IconButton(
              tooltip: 'Eliminar',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.danger),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}

String _slugify(String value) {
  const from = 'áàäâãéèëêíìïîóòöôõúùüûñÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑ';
  const to =   'aaaaaeeeeiiiiooooouuuunAAAAAEEEEIIIIOOOOOUUUUN';
  var out = value.trim().toLowerCase();
  for (var i = 0; i < from.length; i++) {
    out = out.replaceAll(from[i], to[i].toLowerCase());
  }
  out = out.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'(^-|-$)'), '');
  return out.isEmpty ? 'categoria' : out;
}
