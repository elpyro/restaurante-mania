import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/data/repository.dart';
import '../../core/models/restaurant_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../appearance/appearance_screen.dart';
import '../notifications/notifications_screen.dart';
import 'schedule_dialog.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _name;
  late ScheduleConfig _schedule;
  late final TextEditingController _countryCode;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _city;
  late final TextEditingController _currency;
  late final TextEditingController _tableCount;
  late final TextEditingController _aiDescription;
  late final TextEditingController _aiKeywords;
  late final TextEditingController _aiServiceArea;
  late final TextEditingController _aiHighlights;
  late final Map<String, TextEditingController> _paymentLabels;
  late bool _isOpen;
  late bool _showOrderTypeOptions;
  late Map<String, bool> _deliveryOptions;
  late Map<String, bool> _phoneVisibility;
  late List<String> _paymentMethods;
  String? _error;

  @override
  void initState() {
    super.initState();
    final repository = context.read<RestaurantRepository>();
    final settings = repository.settings;
    _name = TextEditingController(text: settings.name);
    _schedule = ScheduleConfig(
      timeZone: settings.timeZone,
      openingDays: List<String>.from(settings.openingDays),
      openTime: settings.openTime,
      closeTime: settings.closeTime,
    );
    _countryCode = TextEditingController(text: settings.countryCode);
    _phone = TextEditingController(text: settings.phone);
    _address = TextEditingController(text: settings.address);
    _city = TextEditingController(text: settings.city);
    _currency = TextEditingController(text: settings.currency);
    _tableCount = TextEditingController(text: '${settings.tableCount}');
    _aiDescription = TextEditingController(text: settings.aiDescription);
    _aiKeywords = TextEditingController(text: settings.aiKeywords);
    _aiServiceArea = TextEditingController(text: settings.aiServiceArea);
    _aiHighlights = TextEditingController(text: settings.aiHighlights);
    _paymentLabels = {
      for (final method in RestaurantSettings.availablePaymentMethods)
        method: TextEditingController(text: settings.paymentLabel(method)),
    };
    _isOpen = settings.isOpen;
    _showOrderTypeOptions = settings.showOrderTypeOptions;
    _deliveryOptions = Map<String, bool>.from(settings.deliveryOptions);
    _phoneVisibility = Map<String, bool>.from(settings.customerPhoneVisibility);
    _paymentMethods = List<String>.from(settings.paymentMethods);
  }

  @override
  void dispose() {
    _name.dispose();
    _countryCode.dispose();
    _phone.dispose();
    _address.dispose();
    _city.dispose();
    _currency.dispose();
    _tableCount.dispose();
    _aiDescription.dispose();
    _aiKeywords.dispose();
    _aiServiceArea.dispose();
    _aiHighlights.dispose();
    for (final controller in _paymentLabels.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _editSchedule() async {
    final updated = await showScheduleDialog(context, current: _schedule);
    if (updated == null || !mounted) return;
    setState(() => _schedule = updated);
  }

  Future<void> _save(RestaurantRepository repository) async {
    if (_name.text.trim().length < 2) {
      setState(() => _error = 'Escribe el nombre del restaurante.');
      return;
    }
    if (!RegExp(r'^\+\d{1,4}$').hasMatch(_countryCode.text.trim())) {
      setState(
        () => _error = 'El indicativo debe empezar con +, por ejemplo +57.',
      );
      return;
    }
    if (_phone.text.replaceAll(RegExp(r'\D'), '').length <= 5) {
      setState(() => _error = 'Escribe un teléfono válido (mínimo 7 dígitos).');
      return;
    }
    if (_city.text.trim().length < 2) {
      setState(() => _error = 'Escribe la ciudad.');
      return;
    }
    if (!RegExp(r'^[A-Za-z]{3}$').hasMatch(_currency.text.trim())) {
      setState(
        () => _error = 'La moneda debe tener 3 letras, por ejemplo COP.',
      );
      return;
    }
    final parsedTableCount = int.tryParse(_tableCount.text.trim());
    if (parsedTableCount == null ||
        parsedTableCount < 0 ||
        parsedTableCount > RestaurantSettings.maxTableCount) {
      setState(
        () => _error =
            'Cantidad de mesas: escribe un número entre 0 y '
            '${RestaurantSettings.maxTableCount}.',
      );
      return;
    }
    if (_paymentMethods.isEmpty) {
      setState(() => _error = 'Activa al menos un método de pago.');
      return;
    }
    if (!_deliveryOptions.values.any((enabled) => enabled)) {
      setState(() => _error = 'Activa al menos una opción de entrega.');
      return;
    }
    setState(() => _error = null);

    final labels = <String, String>{};
    for (final method in _paymentMethods) {
      final label = _paymentLabels[method]?.text.trim() ?? '';
      if (label.isNotEmpty) labels[method] = label;
    }
    final current = repository.settings;
    final next = current.copyWith(
      name: _name.text.trim(),
      hours: _schedule.hoursLabel,
      timeZone: _schedule.timeZone,
      openingDays: List<String>.from(_schedule.openingDays),
      openTime: _schedule.openTime,
      closeTime: _schedule.closeTime,
      countryCode: _countryCode.text.trim(),
      phone: _phone.text.trim(),
      whatsapp: RestaurantSettings.compactNumber(
        _countryCode.text.trim(),
        _phone.text.trim(),
      ),
      address: _address.text.trim(),
      city: _city.text.trim(),
      currency: _currency.text.trim().toUpperCase(),
      isOpen: _isOpen,
      showOrderTypeOptions: _showOrderTypeOptions,
      tableCount: parsedTableCount,
      deliveryOptions: Map<String, bool>.from(_deliveryOptions),
      customerPhoneVisibility: Map<String, bool>.from(_phoneVisibility),
      paymentMethods: List<String>.from(_paymentMethods),
      paymentMethodLabels: labels,
      aiDescription: cleanAiText(_aiDescription.text),
      aiKeywords: cleanAiText(_aiKeywords.text),
      aiServiceArea: cleanAiText(_aiServiceArea.text),
      aiHighlights: cleanAiText(_aiHighlights.text),
    );
    await repository.updateSettings(next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Configuración guardada y sincronizada con la web.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repository = context.watch<RestaurantRepository>();

    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1100;
          final horizontal = wide ? 24.0 : 16.0;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: ListView(
                padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 24),
                children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: HelpHint(
              'Esta pantalla configura los datos publicados en la web y el '
              'comportamiento del POS. Abre una sección, cambia lo necesario y '
              'guarda; Apariencia de la web y Notificaciones se aplican al '
              'instante. Tip: deja los acordeones cerrados hasta usarlos.',
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _error!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.danger,
                ),
              ),
            ),
          _SettingsSection(
            title: 'Datos del restaurante',
            icon: Icons.storefront_outlined,
            children: [
              const HelpHint(
                'Aquí se editan nombre, horario, contacto y métodos de pago '
                'publicados en la web. Úsalo para mantener la información que '
                'ven los clientes y los asistentes de IA. Tip: guarda al terminar.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nombre'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _editSchedule,
                icon: const Icon(Icons.schedule, size: 18),
                label: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Horario · establecer zona horaria y horario de trabajo',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    Text(
                      '${_schedule.hoursLabel} · ${_schedule.timeZone}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF78716C),
                      ),
                    ),
                  ],
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  alignment: Alignment.centerLeft,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _countryCode,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'País',
                        hintText: '+57',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Teléfono',
                        helperText: 'También se usa para WhatsApp',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _city,
                decoration: const InputDecoration(labelText: 'Ciudad'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _address,
                decoration: const InputDecoration(labelText: 'Dirección'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _currency,
                decoration: const InputDecoration(
                  labelText: 'Moneda',
                  hintText: 'COP',
                  helperText: 'Código ISO de 3 letras',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _tableCount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Cantidad de mesas',
                  helperText:
                      'Mesas con las que opera el restaurante (0 = sin mesas).',
                ),
              ),
              const SizedBox(height: 10),
              _switchCard(
                value: _isOpen,
                title: 'Restaurante abierto',
                subtitle: 'Controla si la web pública acepta pedidos.',
                onChanged: (value) => setState(() => _isOpen = value),
              ),
              const SizedBox(height: 18),
              const Text(
                'Métodos de pago',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              ...RestaurantSettings.availablePaymentMethods.map((method) {
                final enabled = _paymentMethods.contains(method);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Checkbox(
                          value: enabled,
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              if (!_paymentMethods.contains(method)) {
                                _paymentMethods.add(method);
                              }
                            } else {
                              _paymentMethods.remove(method);
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: TextField(
                          controller: _paymentLabels[method],
                          enabled: enabled,
                          decoration: InputDecoration(
                            labelText:
                                RestaurantSettings.defaultPaymentLabels[method],
                            hintText: 'Nombre visible en la web',
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _save(repository),
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('Guardar cambios'),
              ),
            ],
          ),
          _SettingsSection(
            title: 'Entrega en la web',
            icon: Icons.delivery_dining_outlined,
            children: [
              const HelpHint(
                'Aquí se define cómo recibe el cliente: recoger, domicilio o '
                'mesa. Úsalo para activar solo lo que ofreces. Tip: deja al '
                'menos una opción activa.',
              ),
              const SizedBox(height: 12),
              _switchCard(
                value: _showOrderTypeOptions,
                title: 'Mostrar «¿Cómo quieres recibirlo?»',
                subtitle:
                    'Si lo desactivas, la web usará un solo tipo de pedido.',
                onChanged: (value) =>
                    setState(() => _showOrderTypeOptions = value),
              ),
              const SizedBox(height: 8),
              _switchCard(
                value: _deliveryOptions['pickup'] ?? true,
                title: 'Para recoger',
                subtitle: 'El cliente recoge en el restaurante.',
                onChanged: (value) =>
                    setState(() => _deliveryOptions['pickup'] = value),
              ),
              const SizedBox(height: 8),
              _switchCard(
                value: _deliveryOptions['delivery'] ?? true,
                title: 'Domicilio',
                subtitle: 'Entrega en la dirección del cliente.',
                onChanged: (value) =>
                    setState(() => _deliveryOptions['delivery'] = value),
              ),
              const SizedBox(height: 8),
              _switchCard(
                value: _deliveryOptions['table'] ?? true,
                title: 'En mesa',
                subtitle: 'Pedido desde la mesa del restaurante.',
                onChanged: (value) =>
                    setState(() => _deliveryOptions['table'] = value),
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              const Text(
                'Mostrar teléfono del cliente',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.ink),
              ),
              const SizedBox(height: 4),
              const HelpHint(
                'Controla quién puede ver el número del cliente y usar "Enviar WhatsApp". '
                'Aplica en cualquier vista del teléfono del cliente.',
              ),
              const SizedBox(height: 8),
              _switchCard(
                value: _phoneVisibility['cashier'] ?? true,
                title: 'Cajeros',
                subtitle: 'Permite ver teléfono/WhatsApp a cajeros.',
                onChanged: (value) => setState(() => _phoneVisibility['cashier'] = value),
              ),
              const SizedBox(height: 8),
              _switchCard(
                value: _phoneVisibility['cook'] ?? false,
                title: 'Cocineros',
                subtitle: 'Permite ver teléfono/WhatsApp a cocineros.',
                onChanged: (value) => setState(() => _phoneVisibility['cook'] = value),
              ),
              const SizedBox(height: 8),
              _switchCard(
                value: _phoneVisibility['waiter'] ?? true,
                title: 'Meseros',
                subtitle: 'Permite ver teléfono/WhatsApp a meseros.',
                onChanged: (value) => setState(() => _phoneVisibility['waiter'] = value),
              ),
              const SizedBox(height: 8),
              _switchCard(
                value: _phoneVisibility['ticket'] ?? true,
                title: 'Tickets',
                subtitle: 'Permite incluir/usar teléfono en tickets.',
                onChanged: (value) => setState(() => _phoneVisibility['ticket'] = value),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _save(repository),
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('Guardar cambios'),
              ),
            ],
          ),
          _SettingsSection(
            title: 'Apariencia de la web',
            icon: Icons.palette_outlined,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: HelpHint(
                  'Aquí se cambian colores, imágenes y textos de la portada. '
                  'Úsalo para refrescar la imagen del restaurante. Tip: los '
                  'cambios se publican al guardar.',
                ),
              ),
              AppearanceScreen(embedded: true),
            ],
          ),
          _SettingsSection(
            title: 'Notificaciones',
            icon: Icons.notifications_none_rounded,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: HelpHint(
                  'Aquí se silencian o ajustan los avisos por categoría. '
                  'Úsalo para reducir interrupciones. Tip: se aplican al instante.',
                ),
              ),
              NotificationsScreen(embedded: true),
            ],
          ),
          _SettingsSection(
            title: 'Datos para IA',
            icon: Icons.auto_awesome_outlined,
            children: [
              const HelpHint(
                'Aquí se escriben los textos de los metadatos y /llms.txt. '
                'Úsalos para que ChatGPT, Gemini y Perplexity describan bien '
                'el restaurante. Tip: sé concreto con comida, zona y horario.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _aiDescription,
                maxLength: RestaurantSettings.aiDescriptionMaxLength,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Descripción para IA',
                  hintText: 'Qué comida sirve y qué experiencia ofrece',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _aiKeywords,
                maxLength: RestaurantSettings.aiKeywordsMaxLength,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Palabras clave',
                  hintText: 'bandeja paisa, ajiaco, restaurante en Medellín',
                  helperText: 'Separa las palabras con comas.',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _aiServiceArea,
                maxLength: RestaurantSettings.aiServiceAreaMaxLength,
                decoration: const InputDecoration(
                  labelText: 'Zona de servicio',
                  hintText: 'Medellín y área metropolitana',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _aiHighlights,
                maxLength: RestaurantSettings.aiHighlightsMaxLength,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Aspectos destacados',
                  hintText: 'Pedidos rápidos, cocina colombiana, domicilio',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _save(repository),
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('Guardar datos de IA'),
              ),
            ],
          ),
        ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _switchCard({
    required bool value,
    required String title,
    required String subtitle,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEDEAE6)),
      ),
      child: SwitchListTile.adaptive(
        value: value,
        onChanged: onChanged,
        title: Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEDEAE6)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          leading: Icon(icon, size: 20, color: AppTheme.brandDark),
          title: Text(
            title,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
            ),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          children: children,
        ),
      ),
    );
  }
}
