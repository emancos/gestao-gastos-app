import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

class ReceiptProcessingException implements Exception {
  const ReceiptProcessingException(this.message);
  final String message;

  @override
  String toString() => message;
}

class PickedReceipt {
  const PickedReceipt({
    required this.localPath,
    required this.fileName,
    required this.mimeType,
    required this.sizeInBytes,
    this.bytes,
  });

  final String localPath;
  final String fileName;
  final String mimeType;
  final int sizeInBytes;

  /// Conteúdo em memória (usado no Flutter Web, onde não há File local).
  final Uint8List? bytes;

  bool get isPdf => mimeType == 'application/pdf';

  String get formattedSize {
    if (sizeInBytes < 1024) return '$sizeInBytes B';
    final kb = sizeInBytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }
}

class ReceiptProcessor {
  /// [jpegQuality] devolve a qualidade JPEG (30 a 100) escolhida nas
  /// Configurações; é consultada a cada compressão.
  ReceiptProcessor({ImagePicker? imagePicker, int Function()? jpegQuality})
    : _imagePicker = imagePicker ?? ImagePicker(),
      _jpegQuality = jpegQuality ?? (() => defaultJpegQuality);

  static const int maxFileSizeBytes =
      5 * 1024 * 1024; // 5 MB (limite do Gateway)
  static const int _maxDimensionPx = 1600;
  static const int defaultJpegQuality = 80;

  final ImagePicker _imagePicker;
  final int Function() _jpegQuality;
  final Uuid _uuid = const Uuid();

  Future<Directory> _receiptsDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/receipts_local');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Tira foto direto da câmera e comprime preservando nitidez dos valores.
  Future<PickedReceipt?> pickFromCamera() async {
    final picked = await _imagePicker.pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.rear,
    );
    if (picked == null) return null;

    final originalName = picked.name.isNotEmpty ? picked.name : 'nota_camera.jpg';
    if (kIsWeb) {
      return _buildWebPickedReceipt(
        bytes: await picked.readAsBytes(),
        originalName: originalName,
      );
    }

    return _compressAndPersistImage(
      sourcePath: picked.path,
      originalName: originalName,
    );
  }

  /// Seleciona imagem da galeria e comprime antes de salvar localmente.
  Future<PickedReceipt?> pickFromGallery() async {
    final picked = await _imagePicker.pickImage(source: ImageSource.gallery);
    if (picked == null) return null;

    final originalName =
        picked.name.isNotEmpty ? picked.name : 'nota_galeria.jpg';
    if (kIsWeb) {
      return _buildWebPickedReceipt(
        bytes: await picked.readAsBytes(),
        originalName: originalName,
      );
    }

    return _compressAndPersistImage(
      sourcePath: picked.path,
      originalName: originalName,
    );
  }

  /// Seleciona arquivo (PDF ou imagem) do armazenamento do dispositivo.
  Future<PickedReceipt?> pickFromFiles() async {
    final fileInfo = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
    );
    if (fileInfo == null) return null;

    if (kIsWeb) {
      final bytes = await fileInfo.readAsBytes();
      if (bytes.isEmpty) {
        throw const ReceiptProcessingException(
          'Não foi possível ler o conteúdo do arquivo selecionado.',
        );
      }
      final ext = (fileInfo.extension ?? _extensionOf(fileInfo.name))
          .toLowerCase();
      final fileName = fileInfo.name.isNotEmpty ? fileInfo.name : 'nota.$ext';
      if (ext != 'pdf' &&
          ext != 'jpg' &&
          ext != 'jpeg' &&
          ext != 'png' &&
          ext != 'webp') {
        throw ReceiptProcessingException(
          'Formato não suportado (.$ext). Use JPG, PNG, WEBP ou PDF.',
        );
      }
      return _buildWebPickedReceipt(
        bytes: bytes,
        originalName: fileName,
        overrideMimeType: _mimeFromExtension(ext),
      );
    }

    final path = fileInfo.path;
    if (path == null) {
      throw const ReceiptProcessingException(
        'Não foi possível acessar o caminho do arquivo selecionado.',
      );
    }

    final ext = (fileInfo.extension ?? _extensionOf(path)).toLowerCase();
    final fileName = fileInfo.name.isNotEmpty ? fileInfo.name : 'nota.$ext';

    if (ext == 'pdf') {
      return _persistPdf(sourcePath: path, originalName: fileName);
    }

    if (ext == 'jpg' || ext == 'jpeg' || ext == 'png' || ext == 'webp') {
      return _compressAndPersistImage(sourcePath: path, originalName: fileName);
    }

    throw ReceiptProcessingException(
      'Formato não suportado (.$ext). Use JPG, PNG, WEBP ou PDF.',
    );
  }

  PickedReceipt _buildWebPickedReceipt({
    required Uint8List bytes,
    required String originalName,
    String? overrideMimeType,
  }) {
    if (bytes.isEmpty) {
      throw const ReceiptProcessingException(
        'O arquivo selecionado está vazio.',
      );
    }
    if (bytes.length > maxFileSizeBytes) {
      throw const ReceiptProcessingException(
        'O arquivo ultrapassa o limite de 5 MB permitido pelo servidor.',
      );
    }
    final ext = _extensionOf(originalName);
    final mime = overrideMimeType ?? _mimeFromExtension(ext);
    return PickedReceipt(
      localPath: '',
      fileName: originalName,
      mimeType: mime,
      sizeInBytes: bytes.length,
      bytes: bytes,
    );
  }

  /// Gera a chave no padrão exigido pelo Micro-Gateway OCI.
  String buildStorageKey({
    required String ownerId,
    required String expenseId,
    required String mimeType,
    String? groupId,
  }) {
    final ext = mimeType == 'application/pdf' ? 'pdf' : 'jpg';
    final fileId = _uuid.v4().replaceAll('-', '');

    if (groupId != null && groupId.isNotEmpty) {
      return 'groups/$groupId/$expenseId/$fileId.$ext';
    }
    return 'users/$ownerId/$expenseId/$fileId.$ext';
  }

  Future<PickedReceipt> _compressAndPersistImage({
    required String sourcePath,
    required String originalName,
  }) async {
    final dir = await _receiptsDir();
    final targetPath = '${dir.path}/${_uuid.v4()}.jpg';

    File outputFile;
    String mimeType = 'image/jpeg';

    try {
      final compressed = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        targetPath,
        minWidth: _maxDimensionPx,
        minHeight: _maxDimensionPx,
        quality: _jpegQuality().clamp(30, 100),
        format: CompressFormat.jpeg,
        keepExif: false,
      );

      if (compressed != null) {
        outputFile = File(compressed.path);
      } else {
        outputFile = await File(sourcePath).copy(targetPath);
      }
    } catch (_) {
      // Fallback seguro caso a plataforma atual (ex: Linux desktop) não tenha plugin nativo
      final ext = _extensionOf(sourcePath);
      final fallbackPath =
          '${dir.path}/${_uuid.v4()}.${ext.isEmpty ? 'jpg' : ext}';
      outputFile = await File(sourcePath).copy(fallbackPath);
      mimeType = _mimeFromExtension(ext);
    }

    final size = await outputFile.length();
    if (size > maxFileSizeBytes) {
      await outputFile.delete();
      throw const ReceiptProcessingException(
        'A imagem ficou acima de 5 MB mesmo após compressão.',
      );
    }

    final cleanName = _replaceExtension(originalName, 'jpg');

    return PickedReceipt(
      localPath: outputFile.path,
      fileName: cleanName,
      mimeType: mimeType,
      sizeInBytes: size,
    );
  }

  Future<PickedReceipt> _persistPdf({
    required String sourcePath,
    required String originalName,
  }) async {
    final source = File(sourcePath);
    final size = await source.length();

    if (size == 0) {
      throw const ReceiptProcessingException(
        'O arquivo PDF selecionado está vazio.',
      );
    }
    if (size > maxFileSizeBytes) {
      throw const ReceiptProcessingException(
        'O PDF ultrapassa o limite de 5 MB permitido pelo servidor.',
      );
    }

    final dir = await _receiptsDir();
    final targetPath = '${dir.path}/${_uuid.v4()}.pdf';
    final copied = await source.copy(targetPath);

    return PickedReceipt(
      localPath: copied.path,
      fileName: originalName,
      mimeType: 'application/pdf',
      sizeInBytes: size,
    );
  }

  String _extensionOf(String path) {
    final dot = path.lastIndexOf('.');
    if (dot == -1 || dot == path.length - 1) return '';
    return path.substring(dot + 1).toLowerCase();
  }

  String _replaceExtension(String fileName, String newExt) {
    final dot = fileName.lastIndexOf('.');
    if (dot == -1) return '$fileName.$newExt';
    return '${fileName.substring(0, dot)}.$newExt';
  }

  String _mimeFromExtension(String ext) => switch (ext) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    'pdf' => 'application/pdf',
    _ => 'image/jpeg',
  };
}
