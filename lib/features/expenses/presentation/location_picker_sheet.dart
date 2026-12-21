import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_providers.dart';
import '../../../core/location/location_service.dart';
import '../domain/expense_location.dart';

/// Abre o seletor de localização (GPS atual ou pesquisa no OpenStreetMap).
/// Retorna o [ExpenseLocation] escolhido ou `null` se o usuário cancelar.
Future<ExpenseLocation?> showLocationPickerSheet(
  BuildContext context, {
  ExpenseLocation? initialLocation,
}) {
  return showModalBottomSheet<ExpenseLocation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) =>
        _LocationPickerSheet(initialLocation: initialLocation),
  );
}

class _LocationPickerSheet extends ConsumerStatefulWidget {
  const _LocationPickerSheet({this.initialLocation});

  final ExpenseLocation? initialLocation;

  @override
  ConsumerState<_LocationPickerSheet> createState() =>
      _LocationPickerSheetState();
}

class _LocationPickerSheetState extends ConsumerState<_LocationPickerSheet> {
  final _searchController = TextEditingController();
  late final TextEditingController _customNameController;

  Timer? _debounce;
  bool _isGettingGps = false;
  bool _isSearching = false;
  LocationException? _error;
  List<ExpenseLocation> _results = const [];
  ExpenseLocation? _selected;
  double? _biasLatitude;
  double? _biasLongitude;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialLocation;
    _biasLatitude = widget.initialLocation?.latitude;
    _biasLongitude = widget.initialLocation?.longitude;
    _customNameController = TextEditingController(
      text: widget.initialLocation?.name ?? '',
    );
    if (_biasLatitude == null || _biasLongitude == null) {
      unawaited(_loadProximityBias());
    }
  }

  Future<void> _loadProximityBias() async {
    final coords = await ref
        .read(locationServiceProvider)
        .tryGetLastKnownCoordinates();
    if (coords != null && mounted) {
      _biasLatitude = coords.latitude;
      _biasLongitude = coords.longitude;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _customNameController.dispose();
    super.dispose();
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
        _customNameController.text = location.name ?? '';
      });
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
            biasLatitude: _biasLatitude,
            biasLongitude: _biasLongitude,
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
      _customNameController.text = place.name ?? '';
      _error = null;
    });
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
                      'Local da despesa',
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
                  hintText: 'Ex: Supermercado, Av. Paulista ou CEP',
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
                        ] else if (_error!.code ==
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
              if (_selected != null) ...[
                const SizedBox(height: 16),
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
