class Weather {
  final String cityName;
  final double lat;
  final double lon;
  final double temperature;
  final double feelsLike;
  final int humidity;
  final double windSpeed;
  final String mainCondition;
  final String description;
  final String iconCode;
  final int pressure;
  final int visibility;
  final int cloudiness;
  final int timezoneOffset;
  final DateTime sunrise;
  final DateTime sunset;

  Weather({
    required this.cityName,
    required this.lat,
    required this.lon,
    required this.temperature,
    required this.feelsLike,
    required this.humidity,
    required this.windSpeed,
    required this.mainCondition,
    required this.description,
    required this.iconCode,
    required this.pressure,
    required this.visibility,
    required this.cloudiness,
    required this.timezoneOffset,
    required this.sunrise,
    required this.sunset,
  });

  bool get isNight => iconCode.endsWith('n');

  DateTime get cityLocalTime =>
      DateTime.now().toUtc().add(Duration(seconds: timezoneOffset));

  factory Weather.fromJson(Map<String, dynamic> json) {
    final timezoneOffset = (json['timezone'] as num?)?.toInt() ?? 0;
    final sunriseSec = (json['sys']?['sunrise'] as num?)?.toInt() ?? 0;
    final sunsetSec = (json['sys']?['sunset'] as num?)?.toInt() ?? 0;

    return Weather(
      cityName: json['name'] ?? '',
      lat: (json['coord']?['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (json['coord']?['lon'] as num?)?.toDouble() ?? 0.0,
      temperature: (json['main']['temp'] as num).toDouble(),
      feelsLike: (json['main']['feels_like'] as num).toDouble(),
      humidity: (json['main']['humidity'] as num).toInt(),
      windSpeed: (json['wind']?['speed'] as num?)?.toDouble() ?? 0.0,
      mainCondition: json['weather'][0]['main'] ?? '',
      description: json['weather'][0]['description'] ?? '',
      iconCode: json['weather'][0]['icon'] ?? '01d',
      pressure: (json['main']?['pressure'] as num?)?.toInt() ?? 0,
      visibility: (json['visibility'] as num?)?.toInt() ?? 10000,
      cloudiness: (json['clouds']?['all'] as num?)?.toInt() ?? 0,
      timezoneOffset: timezoneOffset,
      sunrise: DateTime.fromMillisecondsSinceEpoch(
        sunriseSec * 1000,
        isUtc: true,
      ).add(Duration(seconds: timezoneOffset)),
      sunset: DateTime.fromMillisecondsSinceEpoch(
        sunsetSec * 1000,
        isUtc: true,
      ).add(Duration(seconds: timezoneOffset)),
    );
  }
}
