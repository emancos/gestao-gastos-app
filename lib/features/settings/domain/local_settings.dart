/// Formatos de data disponíveis para exibição.
enum DateFormatOption {
  dayMonthYear('dd/MM/yyyy'),
  monthDayYear('MM/dd/yyyy'),
  yearMonthDay('yyyy-MM-dd');

  const DateFormatOption(this.pattern);

  /// Padrão no formato do pacote `intl` (ex: `DateFormat(option.pattern)`).
  final String pattern;

  static DateFormatOption fromName(String? name) {
    return DateFormatOption.values.firstWhere(
      (option) => option.name == name,
      orElse: () => DateFormatOption.dayMonthYear,
    );
  }
}

/// Preferências específicas DESTE aparelho, guardadas localmente com
/// `shared_preferences`. As preferências que acompanham a conta ficam em
/// `AppSettings` (Firestore).
class LocalSettings {
  const LocalSettings({
    this.hideValues = false,
    this.appLockEnabled = false,
    this.uploadOnWifiOnly = false,
    this.receiptQuality = defaultReceiptQuality,
    this.dateFormat = DateFormatOption.dayMonthYear,
  });

  static const int defaultReceiptQuality = 80;
  static const int minReceiptQuality = 30;
  static const int maxReceiptQuality = 100;

  /// Mostra "R$ •••" no lugar dos valores monetários.
  final bool hideValues;

  /// Exige biometria ou PIN do aparelho ao abrir o app.
  final bool appLockEnabled;

  /// Envia anexos de recibos apenas em Wi-Fi.
  final bool uploadOnWifiOnly;

  /// Qualidade da compressão JPEG dos recibos (30 a 100).
  final int receiptQuality;

  final DateFormatOption dateFormat;

  

  LocalSettings copyWith({
    bool? hideValues,
    bool? appLockEnabled,
    bool? uploadOnWifiOnly,
    int? receiptQuality,
    DateFormatOption? dateFormat,
  }) {
    return LocalSettings(
      hideValues: hideValues ?? this.hideValues,
      appLockEnabled: appLockEnabled ?? this.appLockEnabled,
      uploadOnWifiOnly: uploadOnWifiOnly ?? this.uploadOnWifiOnly,
      receiptQuality: (receiptQuality ?? this.receiptQuality).clamp(
        minReceiptQuality,
        maxReceiptQuality,
      ),
      dateFormat: dateFormat ?? this.dateFormat,
    );
  }
}
