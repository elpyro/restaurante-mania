import 'dart:convert';

/// Estilo visual publicado en la web pública.
///
/// El `preset` viaja como texto (`mania`, `fuego`, `verde`, `noche`, `custom`, etc.)
/// para que la app y la web compartan exactamente el mismo contrato.
enum AppearancePreset {
  mania,
  fuego,
  verde,
  noche,
  tierra,
  oceano,
  uva,
  custom;

  static AppearancePreset fromName(Object? value) {
    if (value is String) {
      for (final preset in AppearancePreset.values) {
        if (preset.name == value.toLowerCase().trim()) return preset;
      }
    }
    return AppearancePreset.mania;
  }
}

const defaultCtaTitle = '¿Hambre? Tu mesa o domicilio te espera.';
const defaultCtaDescription =
    'Abrimos todos los días de Lun–Sáb 11:30–20:30. Haz tu pedido en línea o escríbenos por WhatsApp.';
const defaultHomeSourceLiveText = 'Menú sincronizado en tiempo real';
const defaultHomeSourceDemoText = 'Modo demo con datos semilla';
const defaultHomeFavoritesTitle = 'Favoritos de la casa';
const defaultHomeFavoritesSubtitle =
    'Desliza para descubrir los platos que más se piden.';
const defaultHomeCategoriesTitle = 'Un menú para cada antojo';
const defaultMenuTitle = 'Nuestro menú';
const defaultMenuDescription =
    'Todo se prepara al momento con ingredientes frescos. Busca por nombre o filtra por categoría; agrega tus favoritos al carrito y confirma en segundos.';
const defaultCartSubtitle = 'Ajusta cantidades y continúa cuando estés listo.';
const defaultCartNote = 'Pago contra entrega o en el restaurante.';
const defaultOrderSubtitle = 'Actualizamos el estado automáticamente.';

/// Colores base del estilo propio. La web deriva el resto de la paleta.
const customColorKeys = <String>[
  'brand',
  'accent',
  'surface',
  'surfaceRaised',
  'ink',
  'heroFrom',
  'heroTo',
  'footer',
];

const defaultCustomColors = <String, String>{
  'brand': '#fe7f12',
  'accent': '#059669',
  'surface': '#fffaf5',
  'surfaceRaised': '#ffffff',
  'ink': '#1c1917',
  'heroFrom': '#fff8ed',
  'heroTo': '#ecfdf5',
  'footer': '#1c1917',
};

/// La web solo publica enlaces http(s); un campo vacío se envía como `null`.
String? cleanPublishedUrl(String? value) {
  final text = value?.trim() ?? '';
  return text.isEmpty ? null : text;
}

class RestaurantAppearance {
  const RestaurantAppearance({
    required this.slogan,
    required this.heroTitle,
    required this.heroDescription,
    required this.heroBadge,
    this.ctaTitle = defaultCtaTitle,
    this.ctaDescription = defaultCtaDescription,
    this.homeSourceLiveText = defaultHomeSourceLiveText,
    this.homeSourceDemoText = defaultHomeSourceDemoText,
    this.homeFavoritesTitle = defaultHomeFavoritesTitle,
    this.homeFavoritesSubtitle = defaultHomeFavoritesSubtitle,
    this.homeCategoriesTitle = defaultHomeCategoriesTitle,
    this.menuTitle = defaultMenuTitle,
    this.menuDescription = defaultMenuDescription,
    this.cartSubtitle = defaultCartSubtitle,
    this.cartNote = defaultCartNote,
    this.orderSubtitle = defaultOrderSubtitle,
    this.preset = AppearancePreset.mania,
    this.bannerUrl,
    this.logoUrl,
    this.categoryBackgroundUrl,
    this.customColors = defaultCustomColors,
    this.instagramUrl,
    this.tiktokUrl,
    this.facebookUrl,
    this.gpsUrl,
    this.googlePlaceUrl,
  });

  /// Textos actualmente visibles en la portada de la web.
  static const defaults = RestaurantAppearance(
    slogan: 'Cocina colombiana hecha con calma y servida con cariño.',
    heroTitle: 'El sabor de casa, a un clic de distancia.',
    heroDescription:
        'Pide tu bandeja paisa, un ajiaco bien caliente o una limonada de coco. '
        'Preparamos todo al momento y lo tienes listo en minutos.',
    heroBadge: '🇨🇴 Cocina colombiana · Medellín',
    ctaTitle: defaultCtaTitle,
    ctaDescription: defaultCtaDescription,
    preset: AppearancePreset.mania,
  );

  /// Textos neutros para una instancia recién creada.
  static const generic = RestaurantAppearance(
    slogan: 'Comida lista para compartir, todos los días.',
    heroTitle: 'Tu próxima comida empieza aquí.',
    heroDescription:
        'Explora el menú, elige tu platillo favorito y recíbelo en la mesa o en la puerta. '
        'Cada pedido se prepara al momento.',
    heroBadge: '🍽️ Menú para todos',
    ctaTitle: '¿Listo para pedir?',
    ctaDescription:
        'Elige tus platillos, confirma tu pedido y nosotros nos encargamos del resto.',
    preset: AppearancePreset.tierra,
  );

  // Iguales a los límites que valida la web antes de publicar en Firestore.
  static const sloganMaxLength = 160;
  static const heroTitleMaxLength = 120;
  static const heroDescriptionMaxLength = 500;
  static const heroBadgeMaxLength = 80;
  static const ctaTitleMaxLength = 120;
  static const ctaDescriptionMaxLength = 300;
  static const socialUrlMaxLength = 300;
  static const gpsUrlMaxLength = 500;
  static const googlePlaceUrlMaxLength = 500;

  final String slogan;
  final String heroTitle;
  final String heroDescription;
  final String heroBadge;
  final String ctaTitle;
  final String ctaDescription;
  final String homeSourceLiveText;
  final String homeSourceDemoText;
  final String homeFavoritesTitle;
  final String homeFavoritesSubtitle;
  final String homeCategoriesTitle;
  final String menuTitle;
  final String menuDescription;
  final String cartSubtitle;
  final String cartNote;
  final String orderSubtitle;
  final AppearancePreset preset;
  final String? bannerUrl;
  final String? logoUrl;
  final String? categoryBackgroundUrl;
  final Map<String, String> customColors;
  final String? instagramUrl;
  final String? tiktokUrl;
  final String? facebookUrl;
  final String? gpsUrl;
  final String? googlePlaceUrl;

  RestaurantAppearance copyWith({
    String? slogan,
    String? heroTitle,
    String? heroDescription,
    String? heroBadge,
    String? ctaTitle,
    String? ctaDescription,
    String? homeSourceLiveText,
    String? homeSourceDemoText,
    String? homeFavoritesTitle,
    String? homeFavoritesSubtitle,
    String? homeCategoriesTitle,
    String? menuTitle,
    String? menuDescription,
    String? cartSubtitle,
    String? cartNote,
    String? orderSubtitle,
    AppearancePreset? preset,
    String? bannerUrl,
    bool clearBanner = false,
    String? logoUrl,
    bool clearLogo = false,
    String? categoryBackgroundUrl,
    bool clearCategoryBackground = false,
    Map<String, String>? customColors,
    String? instagramUrl,
    bool clearInstagramUrl = false,
    String? tiktokUrl,
    bool clearTiktokUrl = false,
    String? facebookUrl,
    bool clearFacebookUrl = false,
    String? gpsUrl,
    bool clearGpsUrl = false,
    String? googlePlaceUrl,
    bool clearGooglePlaceUrl = false,
  }) {
    return RestaurantAppearance(
      slogan: slogan ?? this.slogan,
      heroTitle: heroTitle ?? this.heroTitle,
      heroDescription: heroDescription ?? this.heroDescription,
      heroBadge: heroBadge ?? this.heroBadge,
      ctaTitle: ctaTitle ?? this.ctaTitle,
      ctaDescription: ctaDescription ?? this.ctaDescription,
      homeSourceLiveText: homeSourceLiveText ?? this.homeSourceLiveText,
      homeSourceDemoText: homeSourceDemoText ?? this.homeSourceDemoText,
      homeFavoritesTitle: homeFavoritesTitle ?? this.homeFavoritesTitle,
      homeFavoritesSubtitle:
          homeFavoritesSubtitle ?? this.homeFavoritesSubtitle,
      homeCategoriesTitle: homeCategoriesTitle ?? this.homeCategoriesTitle,
      menuTitle: menuTitle ?? this.menuTitle,
      menuDescription: menuDescription ?? this.menuDescription,
      cartSubtitle: cartSubtitle ?? this.cartSubtitle,
      cartNote: cartNote ?? this.cartNote,
      orderSubtitle: orderSubtitle ?? this.orderSubtitle,
      preset: preset ?? this.preset,
      bannerUrl: clearBanner ? null : bannerUrl ?? this.bannerUrl,
      logoUrl: clearLogo ? null : logoUrl ?? this.logoUrl,
      categoryBackgroundUrl: clearCategoryBackground
          ? null
          : categoryBackgroundUrl ?? this.categoryBackgroundUrl,
      customColors: customColors ?? this.customColors,
      instagramUrl:
          clearInstagramUrl ? null : instagramUrl ?? this.instagramUrl,
      tiktokUrl: clearTiktokUrl ? null : tiktokUrl ?? this.tiktokUrl,
      facebookUrl: clearFacebookUrl ? null : facebookUrl ?? this.facebookUrl,
      gpsUrl: clearGpsUrl ? null : gpsUrl ?? this.gpsUrl,
      googlePlaceUrl:
          clearGooglePlaceUrl ? null : googlePlaceUrl ?? this.googlePlaceUrl,
    );
  }

  /// Cuerpo exacto aceptado por `PATCH /api/restaurant/config`.
  /// `null` en imágenes, redes o mapa indica a la web que debe eliminarlos.
  Map<String, dynamic> toJson() => {
        'slogan': slogan,
        'heroTitle': heroTitle,
        'heroDescription': heroDescription,
        'heroBadge': heroBadge,
        'ctaTitle': ctaTitle,
        'ctaDescription': ctaDescription,
        'homeSourceLiveText': homeSourceLiveText,
        'homeSourceDemoText': homeSourceDemoText,
        'homeFavoritesTitle': homeFavoritesTitle,
        'homeFavoritesSubtitle': homeFavoritesSubtitle,
        'homeCategoriesTitle': homeCategoriesTitle,
        'menuTitle': menuTitle,
        'menuDescription': menuDescription,
        'cartSubtitle': cartSubtitle,
        'cartNote': cartNote,
        'orderSubtitle': orderSubtitle,
        'appearance': {
          'preset': preset.name,
          'bannerUrl': bannerUrl,
          'logoUrl': logoUrl,
          'categoryBackgroundUrl': categoryBackgroundUrl,
          if (preset == AppearancePreset.custom)
            'customColors': Map<String, String>.from(customColors),
          'socialLinks': {
            'instagram': cleanPublishedUrl(instagramUrl),
            'tiktok': cleanPublishedUrl(tiktokUrl),
            'facebook': cleanPublishedUrl(facebookUrl),
          },
          'gpsUrl': cleanPublishedUrl(gpsUrl),
          'googlePlaceUrl': cleanPublishedUrl(googlePlaceUrl),
        },
      };

  /// Acepta tanto el cuerpo de la configuración como un `config` anidado en
  /// la respuesta pública de la web (`GET /api/restaurant/config`).
  factory RestaurantAppearance.fromJson(Map<String, dynamic> json) {
    final appearance = json['appearance'];
    final nested = appearance is Map
        ? Map<String, dynamic>.from(appearance)
        : <String, dynamic>{};
    String text(String key, String fallback) {
      final value = json[key] ?? nested[key];
      return value is String ? value : fallback;
    }

    String? asset(String key) {
      final value = nested[key] ?? json[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final rawSocial = nested['socialLinks'] ?? json['socialLinks'];
    final social = rawSocial is Map
        ? Map<String, dynamic>.from(rawSocial)
        : <String, dynamic>{};
    String? socialUrl(String key) => cleanPublishedUrl(social[key] is String
        ? social[key] as String
        : json[key] is String
            ? json[key] as String
            : null);
    final rawColors = nested['customColors'] ?? json['customColors'];
    final colors = <String, String>{};
    if (rawColors is Map) {
      for (final key in customColorKeys) {
        final value = rawColors[key];
        if (value is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
          colors[key] = value.toLowerCase();
        }
      }
    }
    // Compatibilidad: configs viejas (7 colores) no traían surfaceRaised.
    if (!colors.containsKey('surfaceRaised') && colors.containsKey('surface')) {
      colors['surfaceRaised'] = '#ffffff';
    }

    return RestaurantAppearance(
      slogan: text('slogan', defaults.slogan),
      heroTitle: text('heroTitle', defaults.heroTitle),
      heroDescription: text('heroDescription', defaults.heroDescription),
      heroBadge: text('heroBadge', defaults.heroBadge),
      ctaTitle: text('ctaTitle', defaults.ctaTitle),
      ctaDescription: text('ctaDescription', defaults.ctaDescription),
      homeSourceLiveText:
          text('homeSourceLiveText', defaults.homeSourceLiveText),
      homeSourceDemoText:
          text('homeSourceDemoText', defaults.homeSourceDemoText),
      homeFavoritesTitle:
          text('homeFavoritesTitle', defaults.homeFavoritesTitle),
      homeFavoritesSubtitle:
          text('homeFavoritesSubtitle', defaults.homeFavoritesSubtitle),
      homeCategoriesTitle:
          text('homeCategoriesTitle', defaults.homeCategoriesTitle),
      menuTitle: text('menuTitle', defaults.menuTitle),
      menuDescription: text('menuDescription', defaults.menuDescription),
      cartSubtitle: text('cartSubtitle', defaults.cartSubtitle),
      cartNote: text('cartNote', defaults.cartNote),
      orderSubtitle: text('orderSubtitle', defaults.orderSubtitle),
      preset: AppearancePreset.fromName(
        json['preset'] ?? nested['preset'] ?? defaults.preset.name,
      ),
      bannerUrl: asset('bannerUrl'),
      logoUrl: asset('logoUrl'),
      categoryBackgroundUrl: asset('categoryBackgroundUrl'),
      customColors: colors.length == customColorKeys.length
          ? colors
          : Map<String, String>.from(defaultCustomColors),
      instagramUrl: socialUrl('instagram'),
      tiktokUrl: socialUrl('tiktok'),
      facebookUrl: socialUrl('facebook'),
      gpsUrl: asset('gpsUrl'),
      googlePlaceUrl: asset('googlePlaceUrl'),
    );
  }

  static RestaurantAppearance? tryFromStoredJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return RestaurantAppearance.fromJson(decoded);
      }
    } catch (_) {
      // Configuración corrupta: se conservan los valores por defecto.
    }
    return null;
  }

  static RestaurantAppearance fromStoredJson(String raw) =>
      tryFromStoredJson(raw) ?? defaults;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RestaurantAppearance &&
          runtimeType == other.runtimeType &&
          slogan == other.slogan &&
          heroTitle == other.heroTitle &&
          heroDescription == other.heroDescription &&
          heroBadge == other.heroBadge &&
          ctaTitle == other.ctaTitle &&
          ctaDescription == other.ctaDescription &&
          homeSourceLiveText == other.homeSourceLiveText &&
          homeSourceDemoText == other.homeSourceDemoText &&
          homeFavoritesTitle == other.homeFavoritesTitle &&
          homeFavoritesSubtitle == other.homeFavoritesSubtitle &&
          homeCategoriesTitle == other.homeCategoriesTitle &&
          menuTitle == other.menuTitle &&
          menuDescription == other.menuDescription &&
          cartSubtitle == other.cartSubtitle &&
          cartNote == other.cartNote &&
          orderSubtitle == other.orderSubtitle &&
          preset == other.preset &&
          bannerUrl == other.bannerUrl &&
          logoUrl == other.logoUrl &&
          categoryBackgroundUrl == other.categoryBackgroundUrl &&
          instagramUrl == other.instagramUrl &&
          tiktokUrl == other.tiktokUrl &&
          facebookUrl == other.facebookUrl &&
          gpsUrl == other.gpsUrl &&
          googlePlaceUrl == other.googlePlaceUrl &&
          jsonEncode(customColors) == jsonEncode(other.customColors);

  @override
  int get hashCode => Object.hashAll([
        slogan,
        heroTitle,
        heroDescription,
        heroBadge,
        ctaTitle,
        ctaDescription,
        homeSourceLiveText,
        homeSourceDemoText,
        homeFavoritesTitle,
        homeFavoritesSubtitle,
        homeCategoriesTitle,
        menuTitle,
        menuDescription,
        cartSubtitle,
        cartNote,
        orderSubtitle,
        preset,
        bannerUrl,
        logoUrl,
        categoryBackgroundUrl,
        instagramUrl,
        tiktokUrl,
        facebookUrl,
        gpsUrl,
        googlePlaceUrl,
        jsonEncode(customColors),
      ]);
}
