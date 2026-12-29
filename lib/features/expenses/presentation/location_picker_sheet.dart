import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_providers.dart';
import '../../../core/location/location_service.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/expense_location.dart';

/// Abre o seletor de localização (GPS atual, endereço de casa ou pesquisa).
/// Retorna o [ExpenseLocation] escolhido ou `null` se o usuário cancelar.
Future<ExpenseLocation?> showLocationPickerSheet(
  BuildContext context, {
  ExpenseLocation? initialLocation,
  String title = 'Local da despesa',
  bool showHomeShortcut = true,
}) {
  return showModalBottomSheet<ExpenseLocation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _LocationPickerSheet(
      initialLocation: initialLocation,
      title: title,
      showHomeShortcut: showHomeShortcut,
    ),
  );
}

class _LocationPickerSheet extends ConsumerStatefulWidget {
  const _LocationPickerSheet({
    this.initialLocation,
    required this.title,
    required this.showHomeShortcut,
  });

  final ExpenseLocation? initialLocation;
  final String title;
  final bool showHomeShortcut;

  @override
  ConsumerState<_LocationPickerSheet> createState() =>
      _LocationPickerSheetState();
}

class _LocationPickerSheetState extends ConsumerState<_LocationPickerSheet> {
  final _searchController = TextEditingController();
  final _mapController = MapController();
  late final TextEditingController _customNameController;
  late final TextEditingController _manualAddressController;

  Timer? _debounce;
  bool _isGettingGps = false;
  bool _isSearching = false;
  bool _isResolvingMapTap = false;
  bool _showManualEntry = false;
  double _mapZoom = 16.0;
  LocationException? _error;
  List<ExpenseLocation> _results = const [];
  ExpenseLocation? _selected;
  double? _biasLatitude;
  double? _biasLongitude;
  String? _biasLabel;
  bool _biasDisabledByUser = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialLocation;
    _biasLatitude = widget.initialLocation?.latitude;
    _biasLongitude = widget.initialLocation?.longitude;
    if (_biasLatitude != null && _biasLongitude != null) {
      _biasLabel = _extractRegionLabel(widget.initialLocation);
    }
    _customNameController = TextEditingController(
      text: widget.initialLocation?.name ?? '',
    );
    _manualAddressController = TextEditingController(
      text: widget.initialLocation?.address ?? '',
    );
    if (_biasLatitude == null || _biasLongitude == null) {
      unawaited(_loadProximityBias());
    }
  }

  String _extractRegionLabel(ExpenseLocation? loc) {
    if (loc == null) return 'sua região';
    final parts = loc.address
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    // Tenta extrair a cidade/estado quando disponível no endereço formatado
    for (final part in parts) {
      if (part.contains(' - ') && part.length <= 40) {
        return part;
      }
    }
    if (parts.length >= 2) {
      return parts[parts.length - 2];
    }
    return loc.hasName ? loc.name! : 'sua casa';
  }

  Future<void> _loadProximityBias() async {
    final coords = await ref
        .read(locationServiceProvider)
        .tryGetLastKnownCoordinates();
    if (coords != null && mounted) {
      setState(() {
        _biasLatitude = coords.latitude;
        _biasLongitude = coords.longitude;
        _biasLabel = 'sua posição atual';
      });
      _centerMapOn(coords.latitude, coords.longitude);
      return;
    }

    // Fallback automático (essencial na Web): usa o Endereço de Casa salvo em
    // Configurações para priorizar resultados na cidade do usuário.
    final home = ref.read(appSettingsProvider).homeLocation;
    if (home != null && home.hasCoordinates && mounted) {
      setState(() {
        _biasLatitude = home.latitude;
        _biasLongitude = home.longitude;
        _biasLabel = _extractRegionLabel(home);
      });
      _centerMapOn(home.latitude, home.longitude);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _mapController.dispose();
    _searchController.dispose();
    _customNameController.dispose();
    _manualAddressController.dispose();
    super.dispose();
  }

  void _centerMapOn(double? lat, double? lon) {
    if (lat == null || lon == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.move(LatLng(lat, lon), _mapZoom);
      } catch (_) {
        // Mapa ainda não montado na árvore; o initialCenter já usa o ponto.
      }
    });
  }

  Future<void> _onMapTap(LatLng point) async {
    final fallbackAddress = ExpenseLocation.formatCoordinates(
      point.latitude,
      point.longitude,
    );
    setState(() {
      _isResolvingMapTap = true;
      _error = null;
      _biasLatitude = point.latitude;
      _biasLongitude = point.longitude;
      _selected = ExpenseLocation(
        name: _customNameController.text.trim().isNotEmpty
            ? _customNameController.text.trim()
            : null,
        address: fallbackAddress,
        latitude: point.latitude,
        longitude: point.longitude,
        source: ExpenseLocationSource.manual,
        isAddressPending: true,
      );
    });

    final resolved = await ref
        .read(locationServiceProvider)
        .reverseGeocode(point.latitude, point.longitude);

    if (!mounted) return;
    setState(() {
      _isResolvingMapTap = false;
      if (resolved != null) {
        _selected = resolved.copyWith(
          latitude: point.latitude,
          longitude: point.longitude,
          isAddressPending: false,
        );
        if (_customNameController.text.trim().isEmpty && resolved.hasName) {
          _customNameController.text = resolved.name!;
        }
        _manualAddressController.text = resolved.address;
      }
    });
  }

  Future<void> _useCurrentLocation() async {
    setState(() {
      _isGettingGps = true;
      _error = null;
    });

    try {
      final location = await ref
          .read(locationServiceProvider)
          .getCurrentLocation(requestPermissionIfNeeded: true);

      if (!mounted) return;
      setState(() {
        _selected = location;
        _biasLatitude = location.latitude ?? _biasLatitude;
        _biasLongitude = location.longitude ?? _biasLongitude;
        _biasLabel = 'sua posição atual';
        _biasDisabledByUser = false;
        _customNameController.text = location.name ?? '';
      });
      _centerMapOn(location.latitude, location.longitude);
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() => _error = e);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = const LocationException(
          code: LocationErrorCode.positionUnavailable,
          message: 'Não foi possível obter sua localização atual.',
        ),
      );
    } finally {
      if (mounted) setState(() => _isGettingGps = false);
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();

    if (trimmed.length < 3) {
      setState(() {
        _results = const [];
        _isSearching = false;
        if (_error?.code == LocationErrorCode.offline ||
            _error?.code == LocationErrorCode.searchFailed) {
          _error = null;
        }
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 650), () {
      _runSearch(trimmed);
    });
  }

  Future<void> _runSearch(String query) async {
    setState(() {
      _isSearching = true;
      _error = null;
    });

    try {
      final places = await ref
          .read(locationServiceProvider)
          .searchPlaces(
            query,
            biasLatitude: _biasDisabledByUser ? null : _biasLatitude,
            biasLongitude: _biasDisabledByUser ? null : _biasLongitude,
          );
      if (!mounted) return;
      setState(() {
        _results = places;
      });
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _results = const [];
        _error = e;
      });
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _selectResult(ExpenseLocation place) {
    setState(() {
      _selected = place;
      _biasLatitude = place.latitude ?? _biasLatitude;
      _biasLongitude = place.longitude ?? _biasLongitude;
      _customNameController.text = place.name ?? '';
      _manualAddressController.text = place.address;
      _showManualEntry = false;
      _error = null;
    });
    _centerMapOn(place.latitude, place.longitude);
  }

  void _applyManualAddress() {
    final addr = _manualAddressController.text.trim();
    if (addr.length < 4) return;
    final name = _customNameController.text.trim();
    final manual = ExpenseLocation(
      name: name.isNotEmpty ? name : null,
      address: addr,
      latitude: _selected?.latitude ?? _biasLatitude,
      longitude: _selected?.longitude ?? _biasLongitude,
      source: ExpenseLocationSource.manual,
      isAddressPending: false,
    );
    Navigator.pop(context, manual);
  }

  void _confirmSelection() {
    final selected = _selected;
    if (selected == null) return;

    final customName = _customNameController.text.trim();
    final finalLocation = selected.copyWith(
      name: customName.isNotEmpty ? customName : null,
      clearName: customName.isEmpty,
    );

    Navigator.pop(context, finalLocation);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final homeLocation = widget.showHomeShortcut
        ? ref.watch(appSettingsProvider.select((s) => s.homeLocation))
        : null;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.location_on_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _isGettingGps ? null : _useCurrentLocation,
                icon: _isGettingGps
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location_rounded),
                label: Text(
                  _isGettingGps
                      ? 'Obtendo posição atual (GPS)...'
                      : 'Usar minha localização atual (GPS)',
                ),
              ),
              if (homeLocation != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _selected = homeLocation;
                      _biasLatitude = homeLocation.latitude ?? _biasLatitude;
                      _biasLongitude = homeLocation.longitude ?? _biasLongitude;
                      _customNameController.text = homeLocation.hasName
                          ? homeLocation.name!
                          : 'Compra online';
                      _error = null;
                    });
                    _centerMapOn(homeLocation.latitude, homeLocation.longitude);
                  },
                  icon: const Icon(Icons.home_outlined, size: 19),
                  label: Text(
                    'Compra online (${homeLocation.displayTitle})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onChanged: _onSearchChanged,
                onSubmitted: (value) {
                  _debounce?.cancel();
                  if (value.trim().length >= 3) {
                    _runSearch(value.trim());
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Pesquisar loja, endereço ou CEP',
                  hintText: 'Ex: Santa Rita Caicó, mercado 59300000...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _isSearching
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : (_searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchController.clear();
                                  _onSearchChanged('');
                                },
                              )
                            : null),
                ),
              ),
              if (_biasLatitude != null &&
                  _biasLongitude != null &&
                  !_biasDisabledByUser) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(
                    avatar: const Icon(Icons.near_me_outlined, size: 16),
                    label: Text(
                      'Priorizando perto de ${_biasLabel ?? 'sua região'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    deleteButtonTooltipMessage: 'Pesquisar em qualquer cidade',
                    onDeleted: () {
                      setState(() => _biasDisabledByUser = true);
                      final currentQuery = _searchController.text.trim();
                      if (currentQuery.length >= 3) {
                        _runSearch(currentQuery);
                      }
                    },
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 20,
                              color: theme.colorScheme.onErrorContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _error!.message,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_error!.code ==
                            LocationErrorCode.serviceDisabled) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => ref
                                  .read(locationServiceProvider)
                                  .openLocationSettings(),
                              child: const Text('Ativar GPS'),
                            ),
                          ),
                        ] else if (!kIsWeb &&
                            _error!.code ==
                                LocationErrorCode.permissionDeniedForever) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => ref
                                  .read(locationServiceProvider)
                                  .openAppSettings(),
                              child: const Text('Abrir configurações'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
              if (_results.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Resultados encontrados',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _results.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final place = _results[index];
                      final isChosen =
                          _selected != null &&
                          _selected!.latitude == place.latitude &&
                          _selected!.longitude == place.longitude &&
                          _selected!.address == place.address;

                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: Icon(
                          isChosen
                              ? Icons.check_circle_rounded
                              : Icons.place_outlined,
                          color: isChosen
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                        title: Text(
                          place.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: place.hasName
                            ? Text(
                                place.address,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        onTap: () => _selectResult(place),
                      );
                    },
                  ),
                ),
              ] else if (!_isSearching &&
                  _searchController.text.trim().length >= 3 &&
                  _error == null) ...[
                const SizedBox(height: 12),
                Text(
                  'Nenhum local encontrado para essa pesquisa.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: () {
                    setState(() {
                      _showManualEntry = !_showManualEntry;
                      if (_showManualEntry &&
                          _manualAddressController.text.trim().isEmpty &&
                          _searchController.text.trim().isNotEmpty) {
                        _manualAddressController.text =
                            _searchController.text.trim();
                      }
                    });
                  },
                  icon: Icon(
                    _showManualEntry ? Icons.expand_less : Icons.edit_location_alt_outlined,
                    size: 18,
                  ),
                  label: Text(
                    _showManualEntry
                        ? 'Ocultar endereço manual'
                        : 'Não encontrou? Informar endereço manualmente',
                  ),
                ),
              ),
              if (_showManualEntry) ...[
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _manualAddressController,
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Endereço completo',
                            hintText: 'Ex: Rua Exemplo, 123 - Centro, Caicó - RN',
                            prefixIcon: Icon(Icons.home_work_outlined),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _customNameController,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Nome do local (opcional)',
                            hintText: 'Ex: Casa, Trabalho',
                            prefixIcon: Icon(Icons.label_outline),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed:
                              _manualAddressController.text.trim().length >= 4
                              ? _applyManualAddress
                              : null,
                          icon: const Icon(Icons.check_rounded),
                          label: const Text('Usar endereço informado'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Builder(
                builder: (context) {
                  final hasExactCoords = _selected?.hasCoordinates == true;
                  final mapLat = hasExactCoords
                      ? _selected!.latitude!
                      : (_biasLatitude ?? -14.2350);
                  final mapLng = hasExactCoords
                      ? _selected!.longitude!
                      : (_biasLongitude ?? -51.9253);
                  final mapZoom = hasExactCoords
                      ? _mapZoom
                      : (_biasLatitude != null ? 14.0 : 4.5);

                  return _LocationMapPreview(
                    mapController: _mapController,
                    latitude: mapLat,
                    longitude: mapLng,
                    zoom: mapZoom,
                    showPin: hasExactCoords,
                    isResolving: _isResolvingMapTap,
                    onTap: _onMapTap,
                    onZoomChanged: (nextZoom) {
                      setState(() => _mapZoom = nextZoom);
                      _mapController.move(LatLng(mapLat, mapLng), nextZoom);
                    },
                  );
                },
              ),
              if (_selected != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: theme.colorScheme.secondaryContainer.withValues(
                    alpha: 0.55,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _selected!.isAddressPending
                                  ? Icons.gps_fixed_rounded
                                  : Icons.location_on_rounded,
                              size: 20,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _selected!.isAddressPending
                                    ? 'Posição GPS capturada (offline)'
                                    : 'Local selecionado',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _selected!.address,
                          style: theme.textTheme.bodyMedium,
                        ),
                        if (_selected!.isAddressPending) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Sem internet no momento: as coordenadas foram salvas e o '
                            'endereço será preenchido automaticamente ao reconectar.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: _customNameController,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Nome do local (opcional)',
                            hintText: 'Ex: Mercado do Bairro, Padaria Central',
                            prefixIcon: Icon(Icons.storefront_outlined),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _confirmSelection,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Confirmar local'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationMapPreview extends StatelessWidget {
  const _LocationMapPreview({
    required this.mapController,
    required this.latitude,
    required this.longitude,
    required this.zoom,
    required this.isResolving,
    required this.onTap,
    required this.onZoomChanged,
    this.showPin = true,
  });

  final MapController mapController;
  final double latitude;
  final double longitude;
  final double zoom;
  final bool isResolving;
  final ValueChanged<LatLng> onTap;
  final ValueChanged<double> onZoomChanged;
  final bool showPin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final point = LatLng(latitude, longitude);

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 200,
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Stack(
          children: [
            FlutterMap(
              mapController: mapController,
              options: MapOptions(
                initialCenter: point,
                initialZoom: zoom,
                minZoom: 4,
                maxZoom: 19,
                onTap: (_, tappedPoint) => onTap(tappedPoint),
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: kIsWeb
                      ? 'unknown'
                      : 'com.contacerta.app',
                  tileProvider: NetworkTileProvider(
                    silenceExceptions: true,
                  ),
                ),
                if (showPin)
                  MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: Icon(
                        Icons.location_pin,
                        size: 42,
                        color: theme.colorScheme.error,
                        shadows: const [
                          Shadow(
                            color: Colors.black38,
                            blurRadius: 6,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Positioned(
              right: 8,
              top: 8,
              child: Column(
                children: [
                  _MapZoomButton(
                    icon: Icons.add,
                    tooltip: 'Aproximar',
                    onPressed: () =>
                        onZoomChanged((zoom + 1).clamp(4.0, 19.0)),
                  ),
                  const SizedBox(height: 6),
                  _MapZoomButton(
                    icon: Icons.remove,
                    tooltip: 'Afastar',
                    onPressed: () =>
                        onZoomChanged((zoom - 1).clamp(4.0, 19.0)),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isResolving) ...[
                      const SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      isResolving
                          ? 'Atualizando endereço...'
                          : 'Toque no mapa para ajustar o pino',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapZoomButton extends StatelessWidget {
  const _MapZoomButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface.withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(10),
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, size: 18, color: theme.colorScheme.onSurface),
          ),
        ),
      ),
    );
  }
}
