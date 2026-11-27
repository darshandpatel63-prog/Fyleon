import 'gps_format.dart';

/// Pure data + rules of the GPS Camera: stamp settings, location facts, and the text lines that end up on the photo.
/// Nothing here touches Flutter or a plugin, so it is unit tested (test/session20_test.dart).

const defaultStampTitle = 'Fyleon GPS Camera';

// ---------------------------------------------------------------- enums

/// One row of information that can be shown (or hidden) on the stamp.
enum StampField { place, region, address, coordinates, plusCode, date, time, timezone, accuracy, altitude, compass, weather, note, capturedBy }

extension StampFieldInfo on StampField {
  String get label => switch (this) {
        StampField.place => 'Place name',
        StampField.region => 'City, state, country',
        StampField.address => 'Address',
        StampField.coordinates => 'Latitude / longitude',
        StampField.plusCode => 'Plus Code',
        StampField.date => 'Date',
        StampField.time => 'Time',
        StampField.timezone => 'Time zone',
        StampField.accuracy => 'GPS accuracy',
        StampField.altitude => 'Altitude',
        StampField.compass => 'Compass direction',
        StampField.weather => 'Weather',
        StampField.note => 'Custom note / project / hashtag',
        StampField.capturedBy => 'Captured by',
      };
}

enum MapSide { left, right }

enum StampDensity { compact, normal, relaxed }

enum StampPreset { classic, compact, mapDetails }

enum CaptureQuality { maximum, high, balanced }

extension CaptureQualityInfo on CaptureQuality {
  String get label => switch (this) {
        CaptureQuality.maximum => 'Maximum',
        CaptureQuality.high => 'High',
        CaptureQuality.balanced => 'Balanced',
      };

  String get hint => switch (this) {
        CaptureQuality.maximum => 'Full resolution of the camera, JPEG 95',
        CaptureQuality.high => 'Up to about 4000 px, JPEG 92',
        CaptureQuality.balanced => 'Up to about 2560 px, smaller files, JPEG 88',
      };

  /// Longest side of the saved photo (null = keep everything the camera gives).
  int? get maxLongEdge => switch (this) {
        CaptureQuality.maximum => null,
        CaptureQuality.high => 4000,
        CaptureQuality.balanced => 2560,
      };

  int get jpegQuality => switch (this) {
        CaptureQuality.maximum => 95,
        CaptureQuality.high => 92,
        CaptureQuality.balanced => 88,
      };
}

enum AspectChoice { r4x3, r16x9, full }

extension AspectChoiceInfo on AspectChoice {
  String get label => switch (this) {
        AspectChoice.r4x3 => '4:3',
        AspectChoice.r16x9 => '16:9',
        AspectChoice.full => 'Full',
      };

  /// long side / short side. null = "Full" (the ratio of the screen, decided by the screen).
  double? get ratio => switch (this) {
        AspectChoice.r4x3 => 4 / 3,
        AspectChoice.r16x9 => 16 / 9,
        AspectChoice.full => null,
      };
}

// ---------------------------------------------------------------- stamp settings

class StampSettings {
  const StampSettings({
    this.enabled = defaultEnabled,
    this.order = defaultOrder,
    this.customTitle = '',
    this.note = '',
    this.capturedBy = '',
    this.showFlag = true,
    this.showMap = true,
    this.mapSide = MapSide.left,
    this.mapScale = 1.0,
    this.coordFormat = CoordFormat.decimal,
    this.dateStyle = DateStyle.dmy,
    this.hour24 = false,
    this.posX = 0.5,
    this.posY = 1.0,
    this.widthFrac = 0.96,
    this.bgColor = 0xFF000000,
    this.bgOpacity = 0.55,
    this.textColor = 0xFFFFFFFF,
    this.accentColor = 0xFF7DD3FC,
    this.radius = 14,
    this.borderWidth = 0,
    this.borderColor = 0xFFFFFFFF,
    this.shadow = true,
    this.titleScale = 1.0,
    this.detailScale = 1.0,
    this.lineSpacing = 1.0,
    this.density = StampDensity.normal,
  });

  static const defaultEnabled = <StampField>{
    StampField.place,
    StampField.address,
    StampField.coordinates,
    StampField.date,
    StampField.time,
    StampField.timezone,
    StampField.capturedBy,
  };

  static const defaultOrder = <StampField>[
    StampField.place,
    StampField.region,
    StampField.address,
    StampField.coordinates,
    StampField.plusCode,
    StampField.date,
    StampField.time,
    StampField.timezone,
    StampField.accuracy,
    StampField.altitude,
    StampField.compass,
    StampField.weather,
    StampField.note,
    StampField.capturedBy,
  ];

  final Set<StampField> enabled;
  final List<StampField> order;
  final String customTitle;
  final String note;
  final String capturedBy;
  final bool showFlag;
  final bool showMap;
  final MapSide mapSide;
  final double mapScale;
  final CoordFormat coordFormat;
  final DateStyle dateStyle;
  final bool hour24;

  /// Where the stamp sits: 0..1 of the free space (0.5 / 1.0 = bottom centre, the default).
  final double posX;
  final double posY;

  /// Width of the stamp as a fraction of the photo width.
  final double widthFrac;

  // style (colours are 0xAARRGGBB numbers so they save as plain JSON)
  final int bgColor;
  final double bgOpacity;
  final int textColor;
  final int accentColor;
  final double radius;
  final double borderWidth;
  final int borderColor;
  final bool shadow;
  final double titleScale;
  final double detailScale;
  final double lineSpacing;
  final StampDensity density;

  bool has(StampField f) => enabled.contains(f);

  StampSettings withField(StampField f, bool on) {
    final next = Set<StampField>.of(enabled);
    if (on) {
      next.add(f);
    } else {
      next.remove(f);
    }
    return copyWith(enabled: next);
  }

  StampSettings copyWith({
    Set<StampField>? enabled,
    List<StampField>? order,
    String? customTitle,
    String? note,
    String? capturedBy,
    bool? showFlag,
    bool? showMap,
    MapSide? mapSide,
    double? mapScale,
    CoordFormat? coordFormat,
    DateStyle? dateStyle,
    bool? hour24,
    double? posX,
    double? posY,
    double? widthFrac,
    int? bgColor,
    double? bgOpacity,
    int? textColor,
    int? accentColor,
    double? radius,
    double? borderWidth,
    int? borderColor,
    bool? shadow,
    double? titleScale,
    double? detailScale,
    double? lineSpacing,
    StampDensity? density,
  }) {
    return StampSettings(
      enabled: enabled ?? this.enabled,
      order: order ?? this.order,
      customTitle: customTitle ?? this.customTitle,
      note: note ?? this.note,
      capturedBy: capturedBy ?? this.capturedBy,
      showFlag: showFlag ?? this.showFlag,
      showMap: showMap ?? this.showMap,
      mapSide: mapSide ?? this.mapSide,
      mapScale: mapScale ?? this.mapScale,
      coordFormat: coordFormat ?? this.coordFormat,
      dateStyle: dateStyle ?? this.dateStyle,
      hour24: hour24 ?? this.hour24,
      posX: posX ?? this.posX,
      posY: posY ?? this.posY,
      widthFrac: widthFrac ?? this.widthFrac,
      bgColor: bgColor ?? this.bgColor,
      bgOpacity: bgOpacity ?? this.bgOpacity,
      textColor: textColor ?? this.textColor,
      accentColor: accentColor ?? this.accentColor,
      radius: radius ?? this.radius,
      borderWidth: borderWidth ?? this.borderWidth,
      borderColor: borderColor ?? this.borderColor,
      shadow: shadow ?? this.shadow,
      titleScale: titleScale ?? this.titleScale,
      detailScale: detailScale ?? this.detailScale,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      density: density ?? this.density,
    );
  }

  /// Built-in layouts. Colours, texts and the position you chose are kept.
  StampSettings usePreset(StampPreset p) {
    switch (p) {
      case StampPreset.classic:
        return copyWith(
          enabled: defaultEnabled,
          showMap: true,
          showFlag: true,
          mapScale: 1.0,
          widthFrac: 0.96,
          detailScale: 1.0,
          titleScale: 1.0,
          density: StampDensity.normal,
        );
      case StampPreset.compact:
        return copyWith(
          enabled: const {StampField.place, StampField.coordinates, StampField.date, StampField.time, StampField.capturedBy},
          showMap: false,
          showFlag: true,
          widthFrac: 0.7,
          detailScale: 0.92,
          titleScale: 0.9,
          density: StampDensity.compact,
        );
      case StampPreset.mapDetails:
        return copyWith(
          enabled: const {
            StampField.place,
            StampField.region,
            StampField.address,
            StampField.coordinates,
            StampField.plusCode,
            StampField.date,
            StampField.time,
            StampField.timezone,
            StampField.accuracy,
            StampField.altitude,
            StampField.compass,
            StampField.capturedBy,
          },
          showMap: true,
          showFlag: true,
          mapScale: 1.35,
          widthFrac: 0.96,
          detailScale: 1.0,
          titleScale: 1.0,
          density: StampDensity.normal,
        );
    }
  }

  /// Back to the first-use design (bottom centre, reference layout). The texts you typed stay.
  StampSettings resetLayout() => const StampSettings().copyWith(customTitle: customTitle, note: note, capturedBy: capturedBy);

  Map<String, dynamic> toJson() => {
        'enabled': [for (final f in enabled) f.name],
        'order': [for (final f in order) f.name],
        'customTitle': customTitle,
        'note': note,
        'capturedBy': capturedBy,
        'showFlag': showFlag,
        'showMap': showMap,
        'mapSide': mapSide.name,
        'mapScale': mapScale,
        'coordFormat': coordFormat.name,
        'dateStyle': dateStyle.name,
        'hour24': hour24,
        'posX': posX,
        'posY': posY,
        'widthFrac': widthFrac,
        'bgColor': bgColor,
        'bgOpacity': bgOpacity,
        'textColor': textColor,
        'accentColor': accentColor,
        'radius': radius,
        'borderWidth': borderWidth,
        'borderColor': borderColor,
        'shadow': shadow,
        'titleScale': titleScale,
        'detailScale': detailScale,
        'lineSpacing': lineSpacing,
        'density': density.name,
      };

  /// Never throws: unknown / broken values fall back to the defaults, numbers are clamped.
  factory StampSettings.fromJson(Map<String, dynamic> j) {
    const d = StampSettings();
    double dbl(Object? v, double def, double lo, double hi) => v is num ? v.toDouble().clamp(lo, hi).toDouble() : def;
    bool bl(Object? v, bool def) => v is bool ? v : def;
    int col(Object? v, int def) => v is num ? (v.toInt() & 0xFFFFFFFF) : def;
    String str(Object? v) => v is String ? (v.length > 200 ? v.substring(0, 200) : v) : '';
    T pick<T extends Enum>(List<T> all, Object? v, T def) {
      if (v is String) {
        for (final e in all) {
          if (e.name == v) return e;
        }
      }
      return def;
    }

    Set<StampField> fieldsOf(Object? v, Set<StampField> def) {
      if (v is! List) return def;
      final out = <StampField>{};
      for (final n in v) {
        for (final f in StampField.values) {
          if (f.name == n) out.add(f);
        }
      }
      return out;
    }

    List<StampField> orderOf(Object? v) {
      final out = <StampField>[];
      if (v is List) {
        for (final n in v) {
          for (final f in StampField.values) {
            if (f.name == n && !out.contains(f)) out.add(f);
          }
        }
      }
      // every field must be in the list exactly once (a field added in a later version is appended)
      for (final f in StampSettings.defaultOrder) {
        if (!out.contains(f)) out.add(f);
      }
      return out;
    }

    return StampSettings(
      enabled: fieldsOf(j['enabled'], d.enabled),
      order: orderOf(j['order']),
      customTitle: str(j['customTitle']),
      note: str(j['note']),
      capturedBy: str(j['capturedBy']),
      showFlag: bl(j['showFlag'], d.showFlag),
      showMap: bl(j['showMap'], d.showMap),
      mapSide: pick(MapSide.values, j['mapSide'], d.mapSide),
      mapScale: dbl(j['mapScale'], d.mapScale, 0.7, 1.6),
      coordFormat: pick(CoordFormat.values, j['coordFormat'], d.coordFormat),
      dateStyle: pick(DateStyle.values, j['dateStyle'], d.dateStyle),
      hour24: bl(j['hour24'], d.hour24),
      posX: dbl(j['posX'], d.posX, 0, 1),
      posY: dbl(j['posY'], d.posY, 0, 1),
      widthFrac: dbl(j['widthFrac'], d.widthFrac, 0.3, 0.98),
      bgColor: col(j['bgColor'], d.bgColor),
      bgOpacity: dbl(j['bgOpacity'], d.bgOpacity, 0, 1),
      textColor: col(j['textColor'], d.textColor),
      accentColor: col(j['accentColor'], d.accentColor),
      radius: dbl(j['radius'], d.radius, 0, 40),
      borderWidth: dbl(j['borderWidth'], d.borderWidth, 0, 6),
      borderColor: col(j['borderColor'], d.borderColor),
      shadow: bl(j['shadow'], d.shadow),
      titleScale: dbl(j['titleScale'], d.titleScale, 0.6, 1.8),
      detailScale: dbl(j['detailScale'], d.detailScale, 0.6, 1.8),
      lineSpacing: dbl(j['lineSpacing'], d.lineSpacing, 0.8, 1.8),
      density: pick(StampDensity.values, j['density'], d.density),
    );
  }
}

/// A named stamp design. It holds only the DESIGN (fields, layout, colours, your own texts): never a place or a time.
class StampTemplate {
  const StampTemplate(this.name, this.settings);

  final String name;
  final StampSettings settings;

  Map<String, dynamic> toJson() => {'name': name, 'settings': settings.toJson()};

  static StampTemplate? fromJson(Object? j) {
    if (j is! Map) return null;
    final name = j['name'];
    final s = j['settings'];
    if (name is! String || name.trim().isEmpty || s is! Map) return null;
    return StampTemplate(name.trim(), StampSettings.fromJson(s.cast<String, dynamic>()));
  }
}

// ---------------------------------------------------------------- camera preferences

class GpsCamPrefs {
  const GpsCamPrefs({
    this.quality = CaptureQuality.maximum,
    this.aspect = AspectChoice.r4x3,
    this.saveOriginal = false,
    this.exifGps = true,
    this.grid = false,
    this.level = false,
    this.haptic = true,
    this.clickSound = false,
    this.timerSeconds = 0,
    this.lastPhotoPath = '',
  });

  final CaptureQuality quality;
  final AspectChoice aspect;

  /// Also save the photo WITHOUT the stamp (independent of the GPS data in the file).
  final bool saveOriginal;

  /// Write the GPS position into the photo file (EXIF). Independent of what the stamp shows.
  final bool exifGps;
  final bool grid;
  final bool level;
  final bool haptic;
  final bool clickSound;
  final int timerSeconds;

  final String lastPhotoPath;

  GpsCamPrefs copyWith({
    CaptureQuality? quality,
    AspectChoice? aspect,
    bool? saveOriginal,
    bool? exifGps,
    bool? grid,
    bool? level,
    bool? haptic,
    bool? clickSound,
    int? timerSeconds,
    String? lastPhotoPath,
  }) =>
      GpsCamPrefs(
        quality: quality ?? this.quality,
        aspect: aspect ?? this.aspect,
        saveOriginal: saveOriginal ?? this.saveOriginal,
        exifGps: exifGps ?? this.exifGps,
        grid: grid ?? this.grid,
        level: level ?? this.level,
        haptic: haptic ?? this.haptic,
        clickSound: clickSound ?? this.clickSound,
        timerSeconds: timerSeconds ?? this.timerSeconds,
        lastPhotoPath: lastPhotoPath ?? this.lastPhotoPath,
      );

  Map<String, dynamic> toJson() => {
        'quality': quality.name,
        'aspect': aspect.name,
        'saveOriginal': saveOriginal,
        'exifGps': exifGps,
        'grid': grid,
        'level': level,
        'haptic': haptic,
        'clickSound': clickSound,
        'timer': timerSeconds,
        'last': lastPhotoPath,
      };

  factory GpsCamPrefs.fromJson(Map<String, dynamic> j) {
    const d = GpsCamPrefs();
    bool bl(Object? v, bool def) => v is bool ? v : def;
    T pick<T extends Enum>(List<T> all, Object? v, T def) {
      if (v is String) {
        for (final e in all) {
          if (e.name == v) return e;
        }
      }
      return def;
    }

    final t = j['timer'];
    return GpsCamPrefs(
      quality: pick(CaptureQuality.values, j['quality'], d.quality),
      aspect: pick(AspectChoice.values, j['aspect'], d.aspect),
      saveOriginal: bl(j['saveOriginal'], d.saveOriginal),
      exifGps: bl(j['exifGps'], d.exifGps),
      grid: bl(j['grid'], d.grid),
      level: bl(j['level'], d.level),
      haptic: bl(j['haptic'], d.haptic),
      clickSound: bl(j['clickSound'], d.clickSound),
      timerSeconds: (t is num && const [0, 3, 5, 10].contains(t.toInt())) ? t.toInt() : 0,
      lastPhotoPath: j['last'] is String ? j['last'] as String : '',
    );
  }
}

// ---------------------------------------------------------------- location facts

enum FixKind { live, older, manual }

class LocationFix {
  const LocationFix({
    required this.lat,
    required this.lon,
    required this.time,
    this.accuracy,
    this.altitude,
    this.manual = false,
    this.mocked = false,
  });

  final double lat;
  final double lon;

  /// When the phone measured this position.
  final DateTime time;

  /// Metres. null = unknown.
  final double? accuracy;

  /// Metres above sea level. null = the phone did not measure it (never invented).
  final double? altitude;
  final bool manual;

  /// The phone says the position is simulated (a mock-location app).
  final bool mocked;

  static const freshWindow = Duration(seconds: 25);

  Duration age(DateTime now) => now.difference(time);

  FixKind kind(DateTime now) {
    if (manual) return FixKind.manual;
    return age(now) <= freshWindow ? FixKind.live : FixKind.older;
  }
}

class AddressInfo {
  const AddressInfo({this.place, this.region, this.address, this.isoCountry});

  /// Short name of the place (locality / neighbourhood).
  final String? place;

  /// "City, State, Country".
  final String? region;

  /// Street address.
  final String? address;

  /// Two letters, for the flag.
  final String? isoCountry;
}

class WeatherInfo {
  const WeatherInfo({required this.tempC, required this.code, this.windKmh, this.humidity, this.pressureHpa, required this.observed});

  final double tempC;
  final int code;
  final double? windKmh;
  final double? humidity;
  final double? pressureHpa;

  /// UTC time of the observation.
  final DateTime observed;

  /// The weather is only printed when it is not older than 90 minutes at the time of the photo.
  bool freshAt(DateTime t) => t.toUtc().difference(observed).abs() <= const Duration(minutes: 90);

  String line() {
    final parts = <String>['${tempC.round()}°C ${weatherCodeText(code)}'];
    if (windKmh != null) parts.add('Wind ${windKmh!.round()} km/h');
    if (humidity != null) parts.add('Humidity ${humidity!.round()}%');
    if (pressureHpa != null) parts.add('${pressureHpa!.round()} hPa');
    return parts.join(' | ');
  }
}

/// Everything the stamp may print, collected at the moment of the shutter.
class StampData {
  const StampData({required this.time, this.fix, this.address, this.weather, this.heading});

  /// Local time of the photo.
  final DateTime time;
  final LocationFix? fix;
  final AddressInfo? address;
  final WeatherInfo? weather;

  /// Compass heading in degrees (null = no sensor data).
  final double? heading;
}

// ---------------------------------------------------------------- what is printed

class StampLine {
  const StampLine(this.text, [this.maxLines = 2]);

  final String text;
  final int maxLines;
}

class StampContent {
  const StampContent({
    required this.showLogo,
    this.headerTitle,
    this.place,
    this.flag,
    this.lines = const [],
    this.status,
    this.statusWarning = false,
  });

  /// The small Fyleon logo in the header (removed while the one-hour reward is active).
  final bool showLogo;
  final String? headerTitle;
  final String? place;
  final String? flag;
  final List<StampLine> lines;

  /// Honest note about the position ("Last known location (3 min old)", "Manual location", "Location not available"...).
  final String? status;
  final bool statusWarning;

  bool get hasHeader => showLogo || (headerTitle != null && headerTitle!.isNotEmpty);
}

String? _nonBlank(String? s) {
  if (s == null) return null;
  final t = s.trim();
  return t.isEmpty ? null : t;
}

/// Decides, field by field, what goes on the photo. Missing data is left out, never invented.
StampContent buildStampContent(StampData d, StampSettings s, {required bool logoFree}) {
  final fix = d.fix;
  final a = d.address;
  final custom = s.customTitle.trim();
  final String? header = logoFree ? (custom.isEmpty ? null : custom) : (custom.isEmpty ? defaultStampTitle : custom);

  String? status;
  var warn = false;
  if (fix == null) {
    status = 'Location not available';
    warn = true;
  } else {
    switch (fix.kind(d.time)) {
      case FixKind.manual:
        status = 'Manual location';
      case FixKind.older:
        status = 'Last known location (${formatAge(fix.age(d.time))} old)';
        warn = true;
      case FixKind.live:
        if (fix.mocked) {
          status = 'Simulated location';
          warn = true;
        } else if (fix.accuracy != null && accuracyClass(fix.accuracy!) == AccuracyClass.low) {
          status = 'Low GPS accuracy (${formatAccuracy(fix.accuracy!)})';
          warn = true;
        }
    }
  }

  String? place;
  String? flag;
  if (s.has(StampField.place)) {
    place = _nonBlank(a?.place);
    if (place != null && s.showFlag) flag = flagEmoji(a?.isoCountry);
  }

  final lines = <StampLine>[];
  var dateTimeDone = false;
  for (final f in s.order) {
    if (!s.has(f)) continue;
    switch (f) {
      case StampField.place:
        break;
      case StampField.region:
        final v = _nonBlank(a?.region);
        if (v != null) lines.add(StampLine(v, 2));
      case StampField.address:
        final v = _nonBlank(a?.address);
        if (v != null) lines.add(StampLine(v, 3));
      case StampField.coordinates:
        if (fix != null) lines.add(StampLine(formatCoordinates(fix.lat, fix.lon, s.coordFormat), 2));
      case StampField.plusCode:
        if (fix != null) lines.add(StampLine('Plus Code: ${plusCode(fix.lat, fix.lon)}', 1));
      case StampField.date:
      case StampField.time:
      case StampField.timezone:
        if (!dateTimeDone) {
          dateTimeDone = true;
          final parts = <String>[];
          if (s.has(StampField.date)) parts.add(formatDate(d.time, s.dateStyle));
          if (s.has(StampField.time)) parts.add(formatClock(d.time, hour24: s.hour24));
          if (s.has(StampField.timezone)) parts.add(formatOffset(d.time.timeZoneOffset));
          if (parts.isNotEmpty) lines.add(StampLine(parts.join(' '), 2));
        }
      case StampField.accuracy:
        final acc = fix?.accuracy;
        if (fix != null && !fix.manual && acc != null) lines.add(StampLine('Accuracy: ${formatAccuracy(acc)}', 1));
      case StampField.altitude:
        final alt = fix?.altitude;
        if (alt != null) lines.add(StampLine('Altitude: ${alt.toStringAsFixed(1)} m', 1));
      case StampField.compass:
        final h = d.heading;
        if (h != null) lines.add(StampLine('Direction: ${h.round() % 360}° ${compassName(h)}', 1));
      case StampField.weather:
        final w = d.weather;
        if (w != null && w.freshAt(d.time)) lines.add(StampLine(w.line(), 2));
      case StampField.note:
        final v = _nonBlank(s.note);
        if (v != null) lines.add(StampLine(v, 2));
      case StampField.capturedBy:
        final v = _nonBlank(s.capturedBy);
        if (v != null) lines.add(StampLine('Captured by: $v', 2));
    }
  }

  return StampContent(
    showLogo: !logoFree,
    headerTitle: header,
    place: place,
    flag: flag,
    lines: lines,
    status: status,
    statusWarning: warn,
  );
}
