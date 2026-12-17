class HourlyForecast {
  final DateTime dateTime;
  final double temperature;
  final String iconCode;
  final double rainChance; // 0.0 - 1.0 arası

  HourlyForecast({
    required this.dateTime,
    required this.temperature,
    required this.iconCode,
    required this.rainChance,
  });
}

class DailyForecast {
  final DateTime date;
  final double minTemp;
  final double maxTemp;
  final String iconCode;
  final double rainChance;

  DailyForecast({
    required this.date,
    required this.minTemp,
    required this.maxTemp,
    required this.iconCode,
    required this.rainChance,
  });
}

class ForecastData {
  final List<HourlyForecast> hourly;
  final List<DailyForecast> daily;

  ForecastData({
    required this.hourly,
    required this.daily,
  });
}