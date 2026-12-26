import 'dart:io';

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/storage/oci_gateway_service.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../../core/storage/receipt_sync_service.dart';
import '../domain/expense.dart';

class ReceiptViewerScreen extends ConsumerStatefulWidget {
  const ReceiptViewerScreen({super.key, required this.expense});

  final Expense expense;

  @override
  ConsumerState<ReceiptViewerScreen> createState() =>
      _ReceiptViewerScreenState();
}

class _ReceiptViewerScreenState extends ConsumerState<ReceiptViewerScreen> {
  File? _resolvedFile;
  Uint8List? _webBytes;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadReceipt();
  }

  Future<void> _loadReceipt() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final expense = widget.expense;

    try {
      // Na Web não há sistema de arquivos local: baixa direto em memória.
      if (kIsWeb) {
        if (expense.isReceiptPending) {
          if (mounted) {
            setState(() {
              _isLoading = false;
              _errorMessage =
                  'Esta nota fiscal foi adicionada offline em outro dispositivo e ainda está aguardando sincronização.';
            });
          }
          return;
        }
        final key = expense.receiptStorageKey;
        if (key == null || key.isEmpty) {
          throw const OciGatewayException('Chave do anexo não encontrada.');
        }
        final bytes = await ref
            .read(ociGatewayServiceProvider)
            .downloadBytes(key);
        if (mounted) {
          setState(() {
            _webBytes = bytes;
            _isLoading = false;
          });
        }
        return;
      }

      // 1. Se o arquivo local existe neste aparelho, abre instantaneamente (mesmo offline/pendente)
      if (expense.receiptLocalPath != null &&
          expense.receiptLocalPath!.isNotEmpty) {
        final local = File(expense.receiptLocalPath!);
        if (await local.exists()) {
          if (mounted) {
            setState(() {
              _resolvedFile = local;
              _isLoading = false;
            });
          }
          return;
        }
      }

      // 2. Se outro membro ainda não sincronizou a foto do celular dele
      if (expense.isReceiptPending) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'Esta nota fiscal foi adicionada offline por outro membro e ainda está aguardando sincronização.';
          });
        }
        return;
      }

      // 3. Caso contrário, busca no cache permanente ou baixa 1x do Micro-Gateway OCI
      final key = expense.receiptStorageKey;
      if (key == null || key.isEmpty) {
        throw const OciGatewayException('Chave do anexo não encontrada.');
      }

      final file = await ref
          .read(ociGatewayServiceProvider)
          .getReceiptFile(
            storageKey: key,
            existingLocalPath: expense.receiptLocalPath,
          );

      if (mounted) {
        setState(() {
          _resolvedFile = file;
          _isLoading = false;
        });
      }
    } on OciGatewayException catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage =
              'Não foi possível carregar a nota fiscal. Verifique sua conexão.\n($e)';
        });
      }
    }
  }

  Future<void> _retryUploadIfOwner() async {
    final expense = widget.expense;
    if (expense.receiptLocalPath == null || expense.receiptStorageKey == null) {
      return;
    }

    await ref
        .read(receiptSyncServiceProvider)
        .enqueueUpload(
          PendingReceiptUpload(
            expenseId: expense.id,
            ownerId: expense.ownerId,
            groupId: expense.groupId,
            storageKey: expense.receiptStorageKey!,
            localPath: expense.receiptLocalPath!,
            mimeType: expense.receiptMimeType ?? 'image/jpeg',
          ),
        );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tentando sincronizar a nota fiscal agora...'),
        ),
      );
    }
  }

  Future<void> _openPdfExternally(File? file) async {
    if (kIsWeb) {
      final bytes = _webBytes;
      if (bytes == null) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: widget.expense.receiptFileName ?? 'nota_fiscal.pdf',
              mimeType: 'application/pdf',
            ),
          ],
        ),
      );
      return;
    }
    if (file == null) return;
    final result = await OpenFilex.open(file.path);
    if (result.type != ResultType.done && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível abrir o PDF: ${result.message}'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final expense = widget.expense;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(expense.title),
        actions: [
          if (expense.isReceiptPending || expense.isReceiptError)
            IconButton(
              tooltip: 'Sincronizar agora',
              icon: const Icon(Icons.cloud_upload_outlined),
              onPressed: _retryUploadIfOwner,
            ),
          IconButton(
            tooltip: 'Recarregar',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadReceipt,
          ),
        ],
      ),
      body: Column(
        children: [
          if (expense.isReceiptPending || expense.isReceiptError)
            Material(
              color: expense.isReceiptError
                  ? theme.colorScheme.errorContainer
                  : theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      expense.isReceiptError
                          ? Icons.error_outline
                          : Icons.cloud_queue_rounded,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        expense.isReceiptError
                            ? 'Falha no envio anterior. Toque no ícone de nuvem para tentar novamente.'
                            : 'Aguardando conexão para sincronizar com o grupo.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(child: _buildBody(theme, expense)),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme, Expense expense) {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Carregando nota fiscal...'),
          ],
        ),
      );
    }

    final hasContent = kIsWeb ? _webBytes != null : _resolvedFile != null;
    if (_errorMessage != null || !hasContent) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.receipt_long_outlined,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                _errorMessage ?? 'Anexo indisponível.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _loadReceipt,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }

    final file = _resolvedFile;

    if (expense.isReceiptPdf) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.picture_as_pdf_rounded,
                    size: 64,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    expense.receiptFileName ?? 'Nota Fiscal.pdf',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    kIsWeb
                        ? 'Clique abaixo para baixar ou abrir o PDF no navegador.'
                        : 'Arquivo salvo em cache local para acesso offline.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => _openPdfExternally(file),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: Text(kIsWeb ? 'Baixar PDF' : 'Abrir PDF'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      color: Colors.black,
      width: double.infinity,
      height: double.infinity,
      child: Stack(
        children: [
          Center(
            child: InteractiveViewer(
              minScale: 1.0,
              maxScale: 5.0,
              child: kIsWeb
                  ? Image.memory(_webBytes!, fit: BoxFit.contain)
                  : Image.file(file!, fit: BoxFit.contain),
            ),
          ),
          Positioned(
            bottom: 16,
            left: 16,
            right: 16,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'Faça o gesto de pinça para ampliar os valores da nota',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
