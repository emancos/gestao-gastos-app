import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Metadados centrais do aplicativo (marca, versão de fallback e descrição).
class AppInfo {
  AppInfo._();

  static const String name = 'ContaCerta';
  static const String tagline =
      'Finanças pessoais e contas em grupo sempre no azul.';
  static const String description =
      'O ContaCerta ajuda você a organizar despesas pessoais, gastos fixos, '
      'cartões de crédito, parcelamentos e contas divididas em grupo — com '
      'funcionamento offline-first, categorias personalizadas, anexos de notas '
      'fiscais e registro de localização.';

  static const String iconAssetPath = 'assets/icon/app_icon.png';
  static const String fallbackVersion = '1.2.2';
  static const String fallbackBuildNumber = '5';

  static const List<String> highlights = [
    'Resumo mensal com metas, gráficos por categoria e previsão de gastos',
    'Divisão de despesas em grupo com acerto simplificado de dívidas',
    'Controle de cartões, parcelas, gastos fixos e entradas extras',
    'Categorias personalizadas, geolocalização (OpenStreetMap) e recibos offline',
    'Proteção por biometria/PIN e modo de privacidade para ocultar valores',
  ];
}

class AppVersionInfo {
  const AppVersionInfo({
    required this.version,
    required this.buildNumber,
  });

  final String version;
  final String buildNumber;

  String get fullLabel =>
      buildNumber.isNotEmpty ? 'v$version (build $buildNumber)' : 'v$version';
}

/// Lê a versão instalada diretamente dos metadados da plataforma (pubspec.yaml).
final appVersionProvider = FutureProvider<AppVersionInfo>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return AppVersionInfo(
      version: info.version.isNotEmpty ? info.version : AppInfo.fallbackVersion,
      buildNumber: info.buildNumber.isNotEmpty
          ? info.buildNumber
          : AppInfo.fallbackBuildNumber,
    );
  } catch (_) {
    return const AppVersionInfo(
      version: AppInfo.fallbackVersion,
      buildNumber: AppInfo.fallbackBuildNumber,
    );
  }
});
