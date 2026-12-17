import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/weather_model.dart';
import '../models/forecast_model.dart';
import '../models/air_quality_model.dart';

class CitySuggestion {
  final String name;
  final String displayName;
  final String? state;
  final String country;
  final double lat;
  final double lon;

  CitySuggestion({
    required this.name,
    required this.displayName,
    this.state,
    required this.country,
    required this.lat,
    required this.lon,
  });

  String get queryKey => country.isNotEmpty ? '$name, $country' : name;

  String get subtitle {
    final parts = <String>[];
    if (state != null && state!.isNotEmpty && state != displayName) {
      parts.add(state!);
    }
    if (country.isNotEmpty) {
      parts.add(country);
    }
    return parts.join(', ');
  }
}

class WeatherService {
  static const String _currentUrl =
      'https://api.openweathermap.org/data/2.5/weather';
  static const String _forecastUrl =
      'https://api.openweathermap.org/data/2.5/forecast';
  static const String _airUrl =
      'https://api.openweathermap.org/data/2.5/air_pollution';
  static const String _geoUrl =
      'https://api.openweathermap.org/geo/1.0/direct';

  final String apiKey;

  WeatherService(this.apiKey);

  Future<List<CitySuggestion>> searchCities(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return [];

    final uri = Uri.parse(
      '$_geoUrl?q=${Uri.encodeComponent(trimmed)}&limit=6&appid=$apiKey',
    );

    final response = await http.get(uri);
    if (response.statusCode != 200) return [];

    final list = jsonDecode(response.body) as List<dynamic>;
    final seen = <String>{};
    final suggestions = <CitySuggestion>[];

    for (final item in list) {
      final name = (item['name'] ?? '').toString();
      if (name.isEmpty) continue;

      final localNames = item['local_names'] as Map<String, dynamic>?;
      final trName = localNames?['tr']?.toString();
      final displayName =
          (trName != null && trName.isNotEmpty) ? trName : name;
      final state = item['state']?.toString();
      final country = (item['country'] ?? '').toString();

      final uniqueKey =
          '${displayName.toLowerCase()}|${(state ?? '').toLowerCase()}|${country.toLowerCase()}';
      if (seen.contains(uniqueKey)) continue;
      seen.add(uniqueKey);

      suggestions.add(
        CitySuggestion(
          name: name,
          displayName: displayName,
          state: state,
          country: country,
          lat: (item['lat'] as num?)?.toDouble() ?? 0.0,
          lon: (item['lon'] as num?)?.toDouble() ?? 0.0,
        ),
      );
    }

    return suggestions;
  }

  Future<Weather> getWeatherByCity(String cityName) async {
    final uri = Uri.parse(
      '$_currentUrl?q=${Uri.encodeComponent(cityName)}&appid=$apiKey&units=metric&lang=tr',
    );
    return _fetchWeather(uri);
  }

  Future<Weather> getWeatherByLocation(double lat, double lon) async {
    final uri = Uri.parse(
      '$_currentUrl?lat=$lat&lon=$lon&appid=$apiKey&units=metric&lang=tr',
    );
    return _fetchWeather(uri);
  }

  Future<ForecastData> getForecastByCity(String cityName) async {
    final uri = Uri.parse(
      '$_forecastUrl?q=${Uri.encodeComponent(cityName)}&appid=$apiKey&units=metric&lang=tr',
    );
    return _fetchForecast(uri);
  }

  Future<ForecastData> getForecastByLocation(double lat, double lon) async {
    final uri = Uri.parse(
      '$_forecastUrl?lat=$lat&lon=$lon&appid=$apiKey&units=metric&lang=tr',
    );
    return _fetchForecast(uri);
  }

  Future<AirQuality?> getAirQuality(double lat, double lon) async {
    try {
      final uri = Uri.parse('$_airUrl?lat=$lat&lon=$lon&appid=$apiKey');
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return AirQuality.fromJson(data);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<Weather> _fetchWeather(Uri uri) async {
    final response = await http.get(uri);

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return Weather.fromJson(data);
    } else if (response.statusCode == 404) {
      throw Exception('Şehir bulunamadı. Yazımı kontrol edip tekrar dene.');
    } else if (response.statusCode == 401) {
      throw Exception('Geçersiz veya henüz aktifleşmemiş API anahtarı.');
    } else {
      throw Exception('Veri alınamadı (Kod: ${response.statusCode}).');
    }
  }

  Future<ForecastData> _fetchForecast(Uri uri) async {
    final response = await http.get(uri);

    if (response.statusCode != 200) {
      throw Exception('Tahmin verisi alınamadı (Kod: ${response.statusCode}).');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final int timezoneOffset =
        (data['city']?['timezone'] as num?)?.toInt() ?? 0;
    final List<dynamic> list = data['list'] ?? [];

    final List<HourlyForecast> hourly = list.take(8).map((item) {
      final dt = DateTime.fromMillisecondsSinceEpoch(
        (item['dt'] as int) * 1000,
        isUtc: true,
      ).add(Duration(seconds: timezoneOffset));

      return HourlyForecast(
        dateTime: dt,
        temperature: (item['main']['temp'] as num).toDouble(),
        iconCode: item['weather'][0]['icon'] ?? '01d',
        rainChance: (item['pop'] as num?)?.toDouble() ?? 0.0,
      );
    }).toList();

    final Map<String, List> groupedByDay = {};
    for (final item in list) {
      final dt = DateTime.fromMillisecondsSinceEpoch(
        (item['dt'] as int) * 1000,
        isUtc: true,
      ).add(Duration(seconds: timezoneOffset));

      final dayKey =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      groupedByDay.putIfAbsent(dayKey, () => []).add({
        'dt': dt,
        'temp': (item['main']['temp'] as num).toDouble(),
        'min': (item['main']['temp_min'] as num).toDouble(),
        'max': (item['main']['temp_max'] as num).toDouble(),
        'icon': item['weather'][0]['icon'] ?? '01d',
        'pop': (item['pop'] as num?)?.toDouble() ?? 0.0,
      });
    }

    final List<DailyForecast> daily = [];
    for (final entry in groupedByDay.entries.take(5)) {
      final items = entry.value;
      double minTemp = items.first['min'];
      double maxTemp = items.first['max'];
      double maxPop = 0.0;

      for (final item in items) {
        if (item['min'] < minTemp) minTemp = item['min'];
        if (item['max'] > maxTemp) maxTemp = item['max'];
        if (item['pop'] > maxPop) maxPop = item['pop'];
      }

      final middayItem = items.firstWhere(
        (item) =>
            (item['dt'] as DateTime).hour >= 11 &&
            (item['dt'] as DateTime).hour <= 15,
        orElse: () => items[items.length ~/ 2],
      );

      daily.add(
        DailyForecast(
          date: items.first['dt'] as DateTime,
          minTemp: minTemp,
          maxTemp: maxTemp,
          iconCode: middayItem['icon'] as String,
          rainChance: maxPop,
        ),
      );
    }

    return ForecastData(hourly: hourly, daily: daily);
  }
}
