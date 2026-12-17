import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/weather_model.dart';
import '../models/forecast_model.dart';
import '../models/air_quality_model.dart';
import '../services/weather_service.dart';
import '../widgets/weather_background.dart';
import '../secrets.dart';

class _PageWeatherState {
  Weather? weather;
  ForecastData? forecast;
  AirQuality? airQuality;
  DateTime? lastUpdated;
  bool isLoading = false;
  String? errorMessage;
}

class _WidgetMeta {
  final String title;
  final String subtitle;
  final IconData icon;

  const _WidgetMeta({
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

class WeatherScreen extends StatefulWidget {
  const WeatherScreen({super.key});

  @override
  State<WeatherScreen> createState() => _WeatherScreenState();
}

class _WeatherScreenState extends State<WeatherScreen> {
  static const String _gpsKey = '__GPS__';
  static const String _prefsKey = 'saved_cities_v1';
  static const String _cardOrderPrefsKey = 'card_order_v1';
  static const String _hiddenCardsPrefsKey = 'hidden_cards_v1';

  static const List<String> _defaultCardOrder = [
    'outfit',
    'hourly',
    'golden_hour',
    'air_quality',
    'daily',
    'details',
  ];

  static const Map<String, _WidgetMeta> _widgetCatalog = {
    'outfit': _WidgetMeta(
      title: 'Ne Giymeliyim?',
      subtitle: 'Hava durumuna göre kıyafet önerisi',
      icon: Icons.checkroom_rounded,
    ),
    'hourly': _WidgetMeta(
      title: 'Saatlik Tahmin',
      subtitle: '24 saatlik sıcaklık ve yağış',
      icon: Icons.access_time_rounded,
    ),
    'golden_hour': _WidgetMeta(
      title: 'Altın Saat & Işık',
      subtitle: 'Fotoğrafçılar için ışık aralıkları',
      icon: Icons.camera_alt_rounded,
    ),
    'air_quality': _WidgetMeta(
      title: 'Hava Kalitesi (AQI)',
      subtitle: 'PM2.5, PM10 ve ozon değerleri',
      icon: Icons.eco_rounded,
    ),
    'daily': _WidgetMeta(
      title: '5 Günlük Tahmin',
      subtitle: 'Sıcaklık aralığı ve yağış özeti',
      icon: Icons.calendar_today_rounded,
    ),
    'details': _WidgetMeta(
      title: 'Detay Kartları',
      subtitle: 'Nem, rüzgar, basınç, görüş ve güneş',
      icon: Icons.grid_view_rounded,
    ),
  };

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final WeatherService _weatherService = WeatherService(openWeatherApiKey);
  final PageController _pageController = PageController();

  List<String> _savedCities = ['İstanbul', 'Ankara', 'İzmir'];
  List<String> _cardOrder = List<String>.from(_defaultCardOrder);
  Set<String> _hiddenCards = {};
  bool _isEditMode = false;

  final Map<String, _PageWeatherState> _pageStates = {};
  int _currentPage = 0;

  List<String> get _allPages => [_gpsKey, ..._savedCities];

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _initApp() async {
    final prefs = await SharedPreferences.getInstance();
    final storedCities = prefs.getStringList(_prefsKey);
    final storedOrder = prefs.getStringList(_cardOrderPrefsKey);
    final storedHidden = prefs.getStringList(_hiddenCardsPrefsKey);

    setState(() {
      if (storedCities != null && storedCities.isNotEmpty) {
        _savedCities = storedCities;
      }
      if (storedOrder != null && storedOrder.isNotEmpty) {
        final merged = storedOrder
            .where((id) => _defaultCardOrder.contains(id))
            .toList();
        for (final id in _defaultCardOrder) {
          if (!merged.contains(id)) merged.add(id);
        }
        _cardOrder = merged;
      }
      if (storedHidden != null) {
        _hiddenCards = storedHidden
            .where((id) => _defaultCardOrder.contains(id))
            .toSet();
      }
    });

    _loadPage(_gpsKey);
  }

  Future<void> _saveCities() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, _savedCities);
  }

  Future<void> _saveCardOrder() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_cardOrderPrefsKey, _cardOrder);
  }

  Future<void> _saveHiddenCards() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_hiddenCardsPrefsKey, _hiddenCards.toList());
  }

  void _hideWidget(String cardId) {
    setState(() {
      _hiddenCards.add(cardId);
    });
    HapticFeedback.lightImpact();
    _saveHiddenCards();
  }

  void _showWidget(String cardId) {
    setState(() {
      _hiddenCards.remove(cardId);
      if (!_cardOrder.contains(cardId)) {
        _cardOrder.add(cardId);
      }
    });
    HapticFeedback.lightImpact();
    _saveHiddenCards();
    _saveCardOrder();
  }

  void _resetAllWidgets() {
    setState(() {
      _cardOrder = List<String>.from(_defaultCardOrder);
      _hiddenCards.clear();
      _isEditMode = false;
    });
    HapticFeedback.mediumImpact();
    _saveCardOrder();
    _saveHiddenCards();
  }

  void _handleCardReorder(
    List<String> visibleIds,
    int oldIndex,
    int newIndex,
  ) {
    final movingDown = newIndex > oldIndex;
    if (movingDown) newIndex -= 1;
    if (oldIndex == newIndex) return;

    final movedId = visibleIds[oldIndex];
    final targetId = visibleIds[newIndex];

    setState(() {
      _cardOrder.remove(movedId);
      final targetPos = _cardOrder.indexOf(targetId);
      if (targetPos == -1) {
        _cardOrder.add(movedId);
      } else {
        _cardOrder.insert(movingDown ? targetPos + 1 : targetPos, movedId);
      }
    });

    HapticFeedback.lightImpact();
    _saveCardOrder();
  }

  _PageWeatherState _stateFor(String key) {
    return _pageStates.putIfAbsent(key, () => _PageWeatherState());
  }

  Future<void> _loadPage(String key, {bool forceRefresh = false}) async {
    final state = _stateFor(key);
    if (state.isLoading) return;
    if (!forceRefresh && state.weather != null) return;

    setState(() {
      state.isLoading = true;
      state.errorMessage = null;
    });

    try {
      List<dynamic> results;
      if (key == _gpsKey) {
        final pos = await _determinePosition();
        results = await Future.wait([
          _weatherService.getWeatherByLocation(pos.latitude, pos.longitude),
          _weatherService.getForecastByLocation(pos.latitude, pos.longitude),
        ]);
      } else {
        results = await Future.wait([
          _weatherService.getWeatherByCity(key),
          _weatherService.getForecastByCity(key),
        ]);
      }

      final weather = results[0] as Weather;
      final forecast = results[1] as ForecastData;
      final airQuality = await _weatherService.getAirQuality(
        weather.lat,
        weather.lon,
      );

      if (!mounted) return;
      setState(() {
        state.weather = weather;
        state.forecast = forecast;
        state.airQuality = airQuality;
        state.lastUpdated = DateTime.now();
        state.isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        state.errorMessage = e.toString().replaceFirst('Exception: ', '');
        state.isLoading = false;
      });
    }
  }

  Future<Position> _determinePosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception(
        'Konum servisi kapalı. Ayarlardan açıp tekrar dene veya sağa kaydırarak kayıtlı şehirlere geç.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Konum izni reddedildi.');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception(
        'Konum izni kalıcı olarak reddedildi. iPhone Ayarlar > Gizlilik > Konum Servisleri altından izin verebilirsin.',
      );
    }

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
      ),
    );
  }

  Future<void> _addCity(String rawCity) async {
    final city = rawCity.trim();
    if (city.isEmpty) return;

    final existingIndex = _savedCities.indexWhere(
      (c) => c.toLowerCase() == city.toLowerCase(),
    );

    if (existingIndex != -1) {
      final pageIndex = existingIndex + 1;
      _pageController.animateToPage(
        pageIndex,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
      return;
    }

    setState(() {
      _savedCities.add(city);
    });
    await _saveCities();

    final newPageIndex = _allPages.length - 1;
    await _pageController.animateToPage(
      newPageIndex,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
    _loadPage(city);
  }

  Future<void> _removeCity(String city) async {
    final removedIndex = _savedCities.indexOf(city);
    if (removedIndex == -1) return;

    setState(() {
      _savedCities.removeAt(removedIndex);
      _pageStates.remove(city);
      if (_currentPage >= _allPages.length) {
        _currentPage = _allPages.length - 1;
        _pageController.jumpToPage(_currentPage);
      }
    });
    await _saveCities();
  }

 void _openCityManagerSheet() {
    final searchController = TextEditingController();
    Timer? debounce;
    List<CitySuggestion> suggestions = [];
    bool isSearching = false;
    String query = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            void onQueryChanged(String value) {
              final trimmed = value.trim();
              setSheetState(() {
                query = trimmed;
              });

              debounce?.cancel();

              if (trimmed.length < 2) {
                setSheetState(() {
                  suggestions = [];
                  isSearching = false;
                });
                return;
              }

              setSheetState(() {
                isSearching = true;
              });

              debounce = Timer(const Duration(milliseconds: 350), () async {
                try {
                  final results = await _weatherService.searchCities(trimmed);
                  if (!sheetContext.mounted) return;
                  if (searchController.text.trim() != trimmed) return;
                  setSheetState(() {
                    suggestions = results;
                    isSearching = false;
                  });
                } catch (_) {
                  if (!sheetContext.mounted) return;
                  setSheetState(() {
                    suggestions = [];
                    isSearching = false;
                  });
                }
              });
            }

            return Container(
              height: MediaQuery.of(context).size.height * 0.78,
              decoration: const BoxDecoration(
                color: Color(0xFF111827),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Şehirler',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: searchController,
                    style: const TextStyle(color: Colors.white),
                    textInputAction: TextInputAction.search,
                    onChanged: onQueryChanged,
                    onSubmitted: (_) {
                      if (suggestions.isNotEmpty) {
                        debounce?.cancel();
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.pop(sheetContext);
                        final chosen = suggestions.first.queryKey;
                        Future.delayed(const Duration(milliseconds: 250), () {
                          if (mounted) _addCity(chosen);
                        });
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'Şehir ara (yazarken listelenir)...',
                      hintStyle: const TextStyle(color: Colors.white54),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.1),
                      prefixIcon:
                          const Icon(Icons.search, color: Colors.white70),
                      suffixIcon: isSearching
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white70,
                                ),
                              ),
                            )
                          : (query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    color: Colors.white70,
                                  ),
                                  onPressed: () {
                                    searchController.clear();
                                    onQueryChanged('');
                                  },
                                )
                              : null),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Arama yapılıyorsa canlı önerileri, boşsa kayıtlı şehirleri göster
                  Expanded(
                    child: query.isNotEmpty
                        ? _buildSearchSuggestionsList(
                            query: query,
                            isSearching: isSearching,
                            suggestions: suggestions,
                           onSelect: (suggestion) {
                              debounce?.cancel();
                              FocusManager.instance.primaryFocus?.unfocus();
                              Navigator.pop(sheetContext);
                              Future.delayed(
                                const Duration(milliseconds: 250),
                                () {
                                  if (mounted) _addCity(suggestion.queryKey);
                                },
                              );
                            },
                          )
                        : ListView.separated(
                            itemCount: _allPages.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final key = _allPages[index];
                              final isGps = key == _gpsKey;
                              final st = _pageStates[key];
                              final weather = st?.weather;

                              return GestureDetector(
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  _pageController.animateToPage(
                                    index,
                                    duration: const Duration(milliseconds: 350),
                                    curve: Curves.easeInOut,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 16,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: _getBackgroundColors(weather),
                                    ),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: _currentPage == index
                                          ? Colors.white70
                                          : Colors.white24,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                if (isGps) ...[
                                                  const Icon(
                                                    Icons.near_me_rounded,
                                                    color: Colors.white,
                                                    size: 16,
                                                  ),
                                                  const SizedBox(width: 6),
                                                ],
                                                Text(
                                                  isGps
                                                      ? 'Konumum'
                                                      : (weather?.cityName ??
                                                          key),
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 20,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              isGps && weather != null
                                                  ? '${weather.cityName} • ${weather.description}'
                                                  : (weather?.description ??
                                                      'Görüntülemek için dokun'),
                                              style: TextStyle(
                                                color: Colors.white
                                                    .withValues(alpha: 0.8),
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (weather != null)
                                        Text(
                                          '${weather.temperature.round()}°',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 34,
                                            fontWeight: FontWeight.w300,
                                          ),
                                        ),
                                      if (!isGps) ...[
                                        const SizedBox(width: 8),
                                        IconButton(
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            color: Colors.white70,
                                          ),
                                          onPressed: () async {
                                            await _removeCity(key);
                                            setSheetState(() {});
                                          },
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      debounce?.cancel();
      Future.delayed(const Duration(milliseconds: 500), () {
        searchController.dispose();
      });
    });
  }

  Widget _buildSearchSuggestionsList({
    required String query,
    required bool isSearching,
    required List<CitySuggestion> suggestions,
    required void Function(CitySuggestion) onSelect,
  }) {
    if (query.length < 2) {
      return Center(
        child: Text(
          'Arama için en az 2 harf yaz...',
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.55),
            fontSize: 14,
          ),
        ),
      );
    }

    if (isSearching && suggestions.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white70),
      );
    }

    if (suggestions.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.location_off_rounded,
              size: 44,
              color: Colors.white.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 12),
            const Text(
              'Eşleşen şehir bulunamadı',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Yazımı kontrol edip listeden bir şehir seç.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: suggestions.length,
      separatorBuilder: (_, _) => Divider(
        height: 1,
        color: Colors.white.withValues(alpha: 0.1),
      ),
      itemBuilder: (context, index) {
        final item = suggestions[index];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 4,
          ),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.location_on_outlined,
              color: Colors.white70,
              size: 20,
            ),
          ),
          title: Text(
            item.displayName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: item.subtitle.isNotEmpty
              ? Text(
                  item.subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 13,
                  ),
                )
              : null,
          trailing: const Icon(
            Icons.add_circle_outline_rounded,
            color: Color(0xFF60A5FA),
          ),
          onTap: () => onSelect(item),
        );
      },
    );
  }

  // --- YENİ: YANDAN AÇILAN WIDGET KUTUSU (END DRAWER) ---
  Widget _buildWidgetDrawer() {
    final activeIds =
        _cardOrder.where((id) => !_hiddenCards.contains(id)).toList();
    final hiddenIds =
        _cardOrder.where((id) => _hiddenCards.contains(id)).toList();

    return Drawer(
      width: MediaQuery.of(context).size.width * 0.80,
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A).withValues(alpha: 0.86),
              border: Border(
                left: BorderSide(
                  color: Colors.white.withValues(alpha: 0.18),
                  width: 1,
                ),
              ),
            ),
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Başlık
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.widgets_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Widget Kutusu',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white70,
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                  ),

                  // Ekranda Silme Modu Anahtarı
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: const Color(0xFF60A5FA),
                        title: const Text(
                          'Ekranda Silme Modu',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Kartların köşesinde (−) göster',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12,
                          ),
                        ),
                        value: _isEditMode,
                        onChanged: (value) {
                          setState(() {
                            _isEditMode = value;
                          });
                          HapticFeedback.selectionClick();
                        },
                      ),
                    ),
                  ),

                  const SizedBox(height: 8),

                  // Widget Listeleri
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        _buildDrawerSectionTitle(
                          'EKRANDA AKTİF (${activeIds.length})',
                        ),
                        const SizedBox(height: 8),
                        if (activeIds.isEmpty)
                          _buildEmptyDrawerHint(
                            'Ekranda aktif widget yok. Aşağıdan ekleyebilirsin.',
                          )
                        else
                          ...activeIds.map(
                            (id) => _buildDrawerWidgetTile(
                              cardId: id,
                              isActive: true,
                            ),
                          ),

                        const SizedBox(height: 20),

                        _buildDrawerSectionTitle(
                          'KUTUDA BEKLEYENLER (${hiddenIds.length})',
                        ),
                        const SizedBox(height: 8),
                        if (hiddenIds.isEmpty)
                          _buildEmptyDrawerHint(
                            'Tüm widget\'lar şu an ekranda görünüyor.',
                          )
                        else
                          ...hiddenIds.map(
                            (id) => _buildDrawerWidgetTile(
                              cardId: id,
                              isActive: false,
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Alt Sıfırlama Butonu
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _resetAllWidgets,
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Tümünü Varsayılana Sıfırla'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDrawerSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.55),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildEmptyDrawerHint(String text) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.55),
          fontSize: 13,
        ),
      ),
    );
  }

  Widget _buildDrawerWidgetTile({
    required String cardId,
    required bool isActive,
  }) {
    final meta = _widgetCatalog[cardId];
    if (meta == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isActive
            ? Colors.white.withValues(alpha: 0.11)
            : Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isActive
              ? Colors.white.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(meta.icon, color: Colors.white, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  meta.subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: isActive ? 'Ekrandan Kaldır' : 'Ekrana Ekle',
            icon: Icon(
              isActive
                  ? Icons.remove_circle_outline_rounded
                  : Icons.add_circle_rounded,
              color: isActive
                  ? const Color(0xFFF87171)
                  : const Color(0xFF4ADE80),
              size: 24,
            ),
            onPressed: () {
              if (isActive) {
                _hideWidget(cardId);
              } else {
                _showWidget(cardId);
              }
            },
          ),
        ],
      ),
    );
  }

 List<Color> _getBackgroundColors(Weather? weather) {
    final condition = weather?.mainCondition.toLowerCase();
    final isNight = weather?.isNight ?? false;
    final cloudiness = weather?.cloudiness ?? 0;

    if (isNight) {
      switch (condition) {
        case 'clear':
          return [const Color(0xFF0F172A), const Color(0xFF1E3A5F)];
        case 'clouds':
          return [const Color(0xFF1E293B), const Color(0xFF334155)];
        case 'rain':
        case 'drizzle':
        case 'thunderstorm':
          return [const Color(0xFF111827), const Color(0xFF273449)];
        default:
          return [const Color(0xFF132238), const Color(0xFF26425A)];
      }
    }

    switch (condition) {
      case 'clear':
        // Canlı, ferah gündüz gökyüzü
        return [
          const Color(0xFF2998FF),
          const Color(0xFF56B8FF),
          const Color(0xFF8CD3FF),
        ];
      case 'clouds':
        if (cloudiness < 60) {
          // Az / parçalı bulutlu: hâlâ aydınlık ve güneşli hissettiren mavi
          return [
            const Color(0xFF479CE8),
            const Color(0xFF73B9F0),
            const Color(0xFFA2D2F5),
          ];
        }
        // Çok bulutlu / kapalı: koyu gri yerine yumuşak gümüş-mavi
        return [
          const Color(0xFF607D99),
          const Color(0xFF839FB8),
          const Color(0xFFA4BACD),
        ];
      case 'rain':
      case 'drizzle':
      case 'thunderstorm':
        return [const Color(0xFF334155), const Color(0xFF52657A)];
      case 'snow':
        return [const Color(0xFF7BA4E8), const Color(0xFFB4CCF5)];
      default:
        return [const Color(0xFF3894E8), const Color(0xFF72B9F2)];
    }
  }

  String _formatTime(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _formatDuration(Duration duration) {
    final totalMinutes = duration.inMinutes.abs();
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours > 0 && minutes > 0) return '$hours sa $minutes dk';
    if (hours > 0) return '$hours saat';
    return '$minutes dk';
  }

  String _getDayName(DateTime date, int index) {
    if (index == 0) return 'Bugün';
    const days = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
    return days[date.weekday - 1];
  }

  @override
  Widget build(BuildContext context) {
    final currentKey = _allPages[_currentPage.clamp(0, _allPages.length - 1)];
    final currentWeather = _pageStates[currentKey]?.weather;
    final bgColors = _getBackgroundColors(currentWeather);

    return Scaffold(
      key: _scaffoldKey,
      endDrawerEnableOpenDragGesture: false,
      endDrawer: _buildWidgetDrawer(),
      body: Stack(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOut,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: bgColors,
              ),
            ),
          ),
          Positioned.fill(
            child: WeatherBackground(
              condition: currentWeather?.mainCondition,
              isNight: currentWeather?.isNight ?? false,
            ),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: _allPages.length,
                    onPageChanged: (index) {
                      setState(() {
                        _currentPage = index;
                      });
                      _loadPage(_allPages[index]);
                    },
                    itemBuilder: (context, index) {
                      final key = _allPages[index];
                      final state = _stateFor(key);
                      return RefreshIndicator(
                        color: Colors.white,
                        backgroundColor: Colors.black26,
                        onRefresh: () => _loadPage(key, forceRefresh: true),
                        child: _buildPageContent(key, state),
                      );
                    },
                  ),
                ),
                _buildBottomBar(),
              ],
            ),
          ),

          // YENİ: SAĞ KENARDAKİ YÜZEN WIDGET KUTUSU BUTONU
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            right: 0,
            child: _isEditMode
                ? Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: GestureDetector(
                      onTap: () => setState(() => _isEditMode = false),
                      child: _buildGlassCard(
                        borderRadius: 20,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: const Text(
                          'Bitti',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  )
                : GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _scaffoldKey.currentState?.openEndDrawer();
                    },
                    child: ClipRRect(
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(18),
                      ),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(18),
                            ),
                            border: Border(
                              left: BorderSide(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                              top: BorderSide(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                              bottom: BorderSide(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.widgets_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                              if (_hiddenCards.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF4ADE80),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '+${_hiddenCards.length}',
                                    style: const TextStyle(
                                      color: Color(0xFF0F172A),
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        MediaQuery.of(context).padding.bottom + 10,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.22),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.my_location_rounded, color: Colors.white),
            tooltip: 'Konumum',
            onPressed: () {
              _pageController.animateToPage(
                0,
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeInOut,
              );
              _loadPage(_gpsKey, forceRefresh: true);
            },
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_allPages.length, (index) {
                final isActive = index == _currentPage;
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.near_me_rounded,
                      size: isActive ? 14 : 11,
                      color: isActive ? Colors.white : Colors.white38,
                    ),
                  );
                }
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 3.5),
                  width: isActive ? 8 : 6,
                  height: isActive ? 8 : 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isActive ? Colors.white : Colors.white38,
                  ),
                );
              }),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.list_rounded, color: Colors.white, size: 28),
            tooltip: 'Şehirler',
            onPressed: _openCityManagerSheet,
          ),
        ],
      ),
    );
  }

  Widget _buildPageContent(String key, _PageWeatherState state) {
    final isGps = key == _gpsKey;

    if (state.isLoading && state.weather == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 16),
            Text(
              isGps ? 'Konum alınıyor...' : '$key yükleniyor...',
              style: const TextStyle(color: Colors.white70, fontSize: 15),
            ),
          ],
        ),
      );
    }

    if (state.errorMessage != null && state.weather == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 100),
          _buildGlassCard(
            borderRadius: 24,
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(
                  isGps ? Icons.location_off_rounded : Icons.cloud_off_rounded,
                  color: Colors.white,
                  size: 54,
                ),
                const SizedBox(height: 16),
                Text(
                  state.errorMessage!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => _loadPage(key, forceRefresh: true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Tekrar Dene'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF1D4E89),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final weather = state.weather;
    if (weather == null) {
      return const SizedBox.shrink();
    }

    final forecast = state.forecast;
    final airQuality = state.airQuality;
    final formattedDescription = weather.description.isNotEmpty
        ? '${weather.description[0].toUpperCase()}${weather.description.substring(1)}'
        : '';

    final visibleIds = _cardOrder.where((id) {
      if (_hiddenCards.contains(id)) return false;
      switch (id) {
        case 'hourly':
          return forecast != null && forecast.hourly.isNotEmpty;
        case 'daily':
          return forecast != null && forecast.daily.isNotEmpty;
        case 'air_quality':
          return airQuality != null;
        default:
          return true;
      }
    }).toList();

    return ReorderableListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      itemCount: visibleIds.length,
      onReorderStart: (_) => HapticFeedback.mediumImpact(),
      onReorder: (oldIndex, newIndex) =>
          _handleCardReorder(visibleIds, oldIndex, newIndex),
      proxyDecorator: (child, index, animation) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(animation.value);
            return Transform.scale(
              scale: 1.0 + (0.03 * t),
              child: Material(
                color: Colors.transparent,
                elevation: 0,
                child: child,
              ),
            );
          },
        );
      },
      header: Column(
        children: [
          if (isGps)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.near_me_rounded,
                  color: Colors.white70,
                  size: 14,
                ),
                const SizedBox(width: 4),
                Text(
                  'KONUMUM',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.0,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 4),
          Text(
            weather.cityName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${weather.temperature.round()}°',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 88,
              fontWeight: FontWeight.w200,
              color: Colors.white,
              height: 1.0,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            formattedDescription,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
          if (forecast != null && forecast.daily.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Y:${forecast.daily.first.maxTemp.round()}°   D:${forecast.daily.first.minTemp.round()}°',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ],
          if (state.lastUpdated != null) ...[
            const SizedBox(height: 4),
            Text(
              'Son güncelleme: ${_formatTime(state.lastUpdated!)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.65),
              ),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
      footer: visibleIds.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _buildGlassCard(
                borderRadius: 20,
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Icon(
                      Icons.widgets_outlined,
                      color: Colors.white70,
                      size: 40,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Tüm widget\'lar gizlendi',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Sağ üstteki kutudan dilediğin kartları tekrar ekleyebilirsin.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(
                      onPressed: () =>
                          _scaffoldKey.currentState?.openEndDrawer(),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Widget Kutusunu Aç'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF1D4E89),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.drag_indicator_rounded,
                    size: 14,
                    color: Colors.white.withValues(alpha: 0.5),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Sıralamak için basılı tut • Gizlemek için sağ üst kutuyu aç',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
      itemBuilder: (context, index) {
        final cardId = visibleIds[index];
        final cardWidget = _buildCardById(
          cardId,
          weather,
          forecast,
          airQuality,
        );

        return Padding(
          key: ValueKey('${key}_$cardId'),
          padding: const EdgeInsets.only(bottom: 16),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              cardWidget,
              if (_isEditMode)
                Positioned(
                  top: -6,
                  right: -6,
                  child: GestureDetector(
                    onTap: () => _hideWidget(cardId),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.8),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black38,
                            blurRadius: 6,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.remove_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCardById(
    String id,
    Weather weather,
    ForecastData? forecast,
    AirQuality? airQuality,
  ) {
    switch (id) {
      case 'outfit':
        return _buildOutfitCard(weather, forecast);
      case 'hourly':
        return _buildHourlyCard(forecast!.hourly);
      case 'golden_hour':
        return _buildGoldenHourCard(weather);
      case 'air_quality':
        return _buildAirQualityCard(airQuality!);
      case 'daily':
        return _buildDailyCard(forecast!.daily);
      case 'details':
        return _buildDetailGrid(weather);
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildGoldenHourCard(Weather weather) {
    final now = weather.cityLocalTime;
    final morningBlueStart =
        weather.sunrise.subtract(const Duration(minutes: 30));
    final morningGoldEnd = weather.sunrise.add(const Duration(minutes: 60));
    final eveningGoldStart =
        weather.sunset.subtract(const Duration(minutes: 60));
    final eveningBlueEnd = weather.sunset.add(const Duration(minutes: 30));

    String statusTitle;
    String statusBadge;
    Color accentColor;

    if (now.isAfter(weather.sunrise) && now.isBefore(morningGoldEnd)) {
      statusTitle = 'Sabah Altın Saati Aktif';
      statusBadge = 'ŞU AN ALTIN SAAT';
      accentColor = const Color(0xFFFBBF24);
    } else if (now.isAfter(eveningGoldStart) && now.isBefore(weather.sunset)) {
      statusTitle = 'Akşam Altın Saati Aktif';
      statusBadge = 'ŞU AN ALTIN SAAT';
      accentColor = const Color(0xFFFB923C);
    } else if ((now.isAfter(morningBlueStart) && now.isBefore(weather.sunrise)) ||
        (now.isAfter(weather.sunset) && now.isBefore(eveningBlueEnd))) {
      statusTitle = 'Mavi Saat Işığı Aktif';
      statusBadge = 'MAVİ SAAT';
      accentColor = const Color(0xFF60A5FA);
    } else if (now.isBefore(weather.sunrise)) {
      final diff = weather.sunrise.difference(now);
      statusTitle = 'Sabah Altın Saatine ${_formatDuration(diff)}';
      statusBadge = 'SONRAKİ IŞIK';
      accentColor = const Color(0xFFFBBF24);
    } else if (now.isBefore(eveningGoldStart)) {
      final diff = eveningGoldStart.difference(now);
      statusTitle = 'Akşam Altın Saatine ${_formatDuration(diff)}';
      statusBadge = 'SONRAKİ IŞIK';
      accentColor = const Color(0xFFFB923C);
    } else {
      final nextSunrise = weather.sunrise.add(const Duration(days: 1));
      final diff = nextSunrise.difference(now);
      statusTitle = 'Yarınki Altın Saate ${_formatDuration(diff)}';
      statusBadge = 'GECE';
      accentColor = const Color(0xFF818CF8);
    }

    final totalSpan =
        eveningBlueEnd.difference(morningBlueStart).inMinutes.clamp(1, 1440);
    final elapsed = now.difference(morningBlueStart).inMinutes;
    final progress = (elapsed / totalSpan).clamp(0.0, 1.0);

    return _buildGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.camera_alt_rounded,
                size: 15,
                color: Colors.white.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 6),
              Text(
                'ALTIN SAAT & IŞIK',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: Colors.white.withValues(alpha: 0.75),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: accentColor.withValues(alpha: 0.6),
                  ),
                ),
                child: Text(
                  statusBadge,
                  style: TextStyle(
                    color: accentColor,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            statusTitle,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final dotLeft = (constraints.maxWidth - 14) * progress;
              return SizedBox(
                height: 16,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 7,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF3B82F6),
                            Color(0xFFF59E0B),
                            Color(0xFF7DD3FC),
                            Color(0xFFFB923C),
                            Color(0xFF3B82F6),
                          ],
                          stops: [0.0, 0.14, 0.5, 0.86, 1.0],
                        ),
                      ),
                    ),
                    Positioned(
                      left: dotLeft,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: accentColor.withValues(alpha: 0.8),
                              blurRadius: 6,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildLightSlot(
                  icon: Icons.wb_sunny_outlined,
                  iconColor: const Color(0xFFFBBF24),
                  title: 'Sabah Altın',
                  timeRange:
                      '${_formatTime(weather.sunrise)} – ${_formatTime(morningGoldEnd)}',
                  subLabel: 'Mavi: ${_formatTime(morningBlueStart)}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildLightSlot(
                  icon: Icons.wb_twilight_rounded,
                  iconColor: const Color(0xFFFB923C),
                  title: 'Akşam Altın',
                  timeRange:
                      '${_formatTime(eveningGoldStart)} – ${_formatTime(weather.sunset)}',
                  subLabel: 'Mavi: ${_formatTime(eveningBlueEnd)}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLightSlot({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String timeRange,
    required String subLabel,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 5),
              Text(
                title,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            timeRange,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subLabel,
            style: TextStyle(
              color: const Color(0xFF93C5FD).withValues(alpha: 0.9),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOutfitCard(Weather weather, ForecastData? forecast) {
    final feels = weather.feelsLike;
    final condition = weather.mainCondition.toLowerCase();
    final windKmH = weather.windSpeed * 3.6;

    double upcomingRain = 0.0;
    if (forecast != null && forecast.hourly.isNotEmpty) {
      for (final h in forecast.hourly.take(4)) {
        if (h.rainChance > upcomingRain) upcomingRain = h.rainChance;
      }
    }
    final isRainy = condition == 'rain' ||
        condition == 'drizzle' ||
        condition == 'thunderstorm' ||
        upcomingRain >= 0.4;

    String headline;
    String detail;
    final List<String> items = [];

    if (feels <= 5) {
      headline = 'Sıkı Giyin, Hava Buz Gibi';
      detail = 'Katmanlı giyinmek ve rüzgarı kesen kalın bir kaban şart.';
      items.addAll(['🧥 Kalın Mont', '🧣 Atkı & Bere', '🧶 Kazak', '🥾 Bot']);
    } else if (feels <= 12) {
      headline = 'Mont & Kazak Havası';
      detail = 'Özellikle akşam saatlerinde üşütür, kalın bir üst al.';
      items.addAll(['🧥 Mont', '🧶 Kazak / Sweat', '👖 Uzun Pantolon']);
    } else if (feels <= 19) {
      headline = 'Hafif Ceket Yeterli';
      detail = 'Güneşte ılık ama gölgede serinleyen geçiş havası.';
      items.addAll(['🧥 Trençkot / Ceket', '👕 Tişört', '👟 Spor Ayakkabı']);
    } else if (feels <= 26) {
      headline = 'Rahat & Ferah Giyin';
      detail = 'Nefes alan hafif parçalarla gün boyu konforlu olursun.';
      items.addAll(['👕 Tişört', '👖 İnce Pantolon', '👟 Sneaker']);
    } else {
      headline = 'Sıcak Hava, İnce Giyin';
      detail = 'Açık renkli, terletmeyen kıyafetler seç ve su içmeyi unutma.';
      items.addAll(['👕 İnce Tişört', '🩳 Şort', '🧢 Şapka']);
    }

    if (isRainy) {
      items.add('☂️ Şemsiye');
    } else if (!weather.isNight && condition == 'clear' && feels >= 16) {
      items.add('🕶️ Güneş Gözlüğü');
    }

    if (windKmH >= 25 && !items.any((e) => e.contains('Mont'))) {
      items.add('🌬️ Rüzgarlık');
    }

    return _buildGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.checkroom_rounded,
                size: 15,
                color: Colors.white.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 6),
              Text(
                'NE GİYMELİYİM?',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: Colors.white.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            headline,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 19,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            detail,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 13.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: items.map((label) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildAirQualityCard(AirQuality aq) {
    Color badgeColor;
    switch (aq.aqi) {
      case 1:
        badgeColor = const Color(0xFF4ADE80);
        break;
      case 2:
        badgeColor = const Color(0xFFFACC15);
        break;
      case 3:
        badgeColor = const Color(0xFFFB923C);
        break;
      case 4:
        badgeColor = const Color(0xFFF87171);
        break;
      default:
        badgeColor = const Color(0xFFC084FC);
    }

    final indicatorFraction = ((aq.aqi - 1) / 4).clamp(0.0, 1.0);

    return _buildGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.eco_rounded,
                size: 15,
                color: Colors.white.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 6),
              Text(
                'HAVA KALİTESİ',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: Colors.white.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${aq.aqi} - ${aq.label}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            aq.advice,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final dotLeft = (constraints.maxWidth - 12) * indicatorFraction;
              return SizedBox(
                height: 14,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 6,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF4ADE80),
                            Color(0xFFFACC15),
                            Color(0xFFFB923C),
                            Color(0xFFF87171),
                            Color(0xFFC084FC),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: dotLeft,
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.black26,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildPollutantBadge('PM2.5', '${aq.pm25.toStringAsFixed(1)} µg'),
              _buildPollutantBadge('PM10', '${aq.pm10.toStringAsFixed(1)} µg'),
              _buildPollutantBadge(
                'Ozon (O₃)',
                '${aq.o3.toStringAsFixed(1)} µg',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPollutantBadge(String name, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            name,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailGrid(Weather weather) {
    final visibilityKm = (weather.visibility / 1000).toStringAsFixed(1);
    final windKmH = (weather.windSpeed * 3.6).round();

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 14,
      crossAxisSpacing: 14,
      childAspectRatio: 1.25,
      children: [
        _buildMetricCard(
          icon: Icons.thermostat_rounded,
          title: 'HİSSEDİLEN',
          value: '${weather.feelsLike.round()}°',
          subtitle: weather.feelsLike > weather.temperature
              ? 'Nemden dolayı daha sıcak.'
              : 'Rüzgar daha serin hissettiriyor.',
        ),
        _buildMetricCard(
          icon: Icons.water_drop_rounded,
          title: 'NEM',
          value: '%${weather.humidity}',
          subtitle: 'Bulutluluk oranı %${weather.cloudiness}.',
        ),
        _buildMetricCard(
          icon: Icons.air_rounded,
          title: 'RÜZGAR',
          value: '$windKmH km/s',
          subtitle: '${weather.windSpeed.toStringAsFixed(1)} m/s hızında.',
        ),
        _buildMetricCard(
          icon: Icons.wb_twilight_rounded,
          title: weather.isNight ? 'GÜN DOĞUMU' : 'GÜN BATIMI',
          value: _formatTime(weather.isNight ? weather.sunrise : weather.sunset),
          subtitle: weather.isNight
              ? 'Gün batımı: ${_formatTime(weather.sunset)}'
              : 'Gün doğumu: ${_formatTime(weather.sunrise)}',
        ),
        _buildMetricCard(
          icon: Icons.speed_rounded,
          title: 'BASINÇ',
          value: '${weather.pressure} hPa',
          subtitle: weather.pressure >= 1013
              ? 'Yüksek basınç hakim.'
              : 'Alçak basınç hakim.',
        ),
        _buildMetricCard(
          icon: Icons.visibility_rounded,
          title: 'GÖRÜŞ',
          value: '$visibilityKm km',
          subtitle: weather.visibility >= 9000
              ? 'Görüş mesafesi açık.'
              : 'Kısmen puslu görüş.',
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required IconData icon,
    required String title,
    required String value,
    required String subtitle,
  }) {
    return _buildGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: Colors.white.withValues(alpha: 0.7)),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: Colors.white.withValues(alpha: 0.78),
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHourlyCard(List<HourlyForecast> hourlyList) {
    return _buildGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Icon(
                  Icons.access_time_rounded,
                  size: 14,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
                const SizedBox(width: 6),
                Text(
                  'SAATLİK TAHMİN',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Divider(
            height: 1,
            color: Colors.white.withValues(alpha: 0.18),
            indent: 16,
            endIndent: 16,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 108,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: hourlyList.length,
              separatorBuilder: (_, _) => const SizedBox(width: 22),
              itemBuilder: (context, index) {
                final item = hourlyList[index];
                final timeLabel = index == 0
                    ? 'Şimdi'
                    : '${item.dateTime.hour.toString().padLeft(2, '0')}:00';
                final rainPercent = (item.rainChance * 100).round();

                return Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      timeLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Column(
                      children: [
                        Image.network(
                          'https://openweathermap.org/img/wn/${item.iconCode}@2x.png',
                          width: 36,
                          height: 36,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.wb_sunny_rounded,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        if (rainPercent >= 10)
                          Text(
                            '%$rainPercent',
                            style: const TextStyle(
                              color: Color(0xFF7DD3FC),
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        else
                          const SizedBox(height: 13),
                      ],
                    ),
                    Text(
                      '${item.temperature.round()}°',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDailyCard(List<DailyForecast> dailyList) {
    final overallMin =
        dailyList.map((d) => d.minTemp).reduce((a, b) => a < b ? a : b);
    final overallMax =
        dailyList.map((d) => d.maxTemp).reduce((a, b) => a > b ? a : b);
    final totalRange =
        (overallMax - overallMin).abs() < 1 ? 1.0 : (overallMax - overallMin);

    return _buildGlassCard(
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: 14,
                color: Colors.white.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 6),
              Text(
                '5 GÜNLÜK TAHMİN',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: Colors.white.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...List.generate(dailyList.length, (index) {
            final day = dailyList[index];
            final rainPercent = (day.rainChance * 100).round();

            return Column(
              children: [
                Divider(
                  height: 1,
                  color: Colors.white.withValues(alpha: 0.18),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 58,
                        child: Text(
                          _getDayName(day.date, index),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        child: Column(
                          children: [
                            Image.network(
                              'https://openweathermap.org/img/wn/${day.iconCode}@2x.png',
                              width: 32,
                              height: 32,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.cloud,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                            if (rainPercent >= 20)
                              Text(
                                '%$rainPercent',
                                style: const TextStyle(
                                  color: Color(0xFF7DD3FC),
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 34,
                        child: Text(
                          '${day.minTemp.round()}°',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final barWidth = constraints.maxWidth;
                            final startFraction =
                                ((day.minTemp - overallMin) / totalRange)
                                    .clamp(0.0, 1.0);
                            final endFraction =
                                ((day.maxTemp - overallMin) / totalRange)
                                    .clamp(0.0, 1.0);

                            final leftOffset = barWidth * startFraction;
                            final activeWidth =
                                (barWidth * (endFraction - startFraction))
                                    .clamp(10.0, barWidth);

                            return Stack(
                              children: [
                                Container(
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                Positioned(
                                  left: leftOffset,
                                  width: activeWidth,
                                  child: Container(
                                    height: 5,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFF60A5FA),
                                          Color(0xFFFACC15),
                                          Color(0xFFFB923C),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 34,
                        child: Text(
                          '${day.maxTemp.round()}°',
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildGlassCard({
    required Widget child,
    required double borderRadius,
    required EdgeInsetsGeometry padding,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.25),
              width: 1.0,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}