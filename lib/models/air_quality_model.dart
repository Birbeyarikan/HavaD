class AirQuality {
  final int aqi; // 1: İyi, 2: Orta, 3: Hassas, 4: Kötü, 5: Çok Kötü
  final double pm25;
  final double pm10;
  final double o3;

  AirQuality({
    required this.aqi,
    required this.pm25,
    required this.pm10,
    required this.o3,
  });

  String get label {
    switch (aqi) {
      case 1:
        return 'İyi';
      case 2:
        return 'Orta';
      case 3:
        return 'Hassas';
      case 4:
        return 'Kötü';
      case 5:
        return 'Çok Kötü';
      default:
        return 'Bilinmiyor';
    }
  }

  String get advice {
    switch (aqi) {
      case 1:
        return 'Hava oldukça temiz, açık havada spor ve yürüyüş için ideal.';
      case 2:
        return 'Hava kalitesi genel olarak kabul edilebilir seviyede.';
      case 3:
        return 'Hassas bünyeler uzun süreli açık hava aktivitesini azaltabilir.';
      case 4:
        return 'Kirlilik yüksek, dışarıda yoğun egzersizden kaçınmak iyi olur.';
      case 5:
        return 'Hava kalitesi sağlıksız seviyede, mümkünse kapalı alanda kal.';
      default:
        return 'Hava kalitesi verisi değerlendirilemedi.';
    }
  }

  factory AirQuality.fromJson(Map<String, dynamic> json) {
    final list = json['list'] as List<dynamic>? ?? [];
    if (list.isEmpty) {
      return AirQuality(aqi: 1, pm25: 0, pm10: 0, o3: 0);
    }
    final first = list.first as Map<String, dynamic>;
    final components = first['components'] as Map<String, dynamic>? ?? {};

    return AirQuality(
      aqi: (first['main']?['aqi'] as num?)?.toInt() ?? 1,
      pm25: (components['pm2_5'] as num?)?.toDouble() ?? 0.0,
      pm10: (components['pm10'] as num?)?.toDouble() ?? 0.0,
      o3: (components['o3'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
