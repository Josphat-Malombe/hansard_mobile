import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfx/pdfx.dart';

import '../../core/errors/api_failure.dart';
import '../../core/widgets/studio_widgets.dart';
import '../operations/operations.dart';
import 'document_service.dart';

class PrivatePdfScreen extends ConsumerStatefulWidget {
  const PrivatePdfScreen({
    super.key,
    required this.id,
    this.publication = false,
  });
  final String id;
  final bool publication;
  @override
  ConsumerState<PrivatePdfScreen> createState() => _PrivatePdfState();
}

class _PrivatePdfState extends ConsumerState<PrivatePdfScreen> {
  PrivateDocuments? service;
  Operations? op;
  PdfControllerPinch? controller;
  String? path;
  ApiFailure? failure;
  int page = 1, pages = 0;
  bool loading = true;
  String get key =>
      '${widget.publication ? 'publication' : 'document'}:${widget.id}';
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> load() async {
    try {
      service = ref.read(documentsProvider);
      op = ref.read(operationsProvider);
      op?.cleanup.add(revoke);
      op?.accessLost.add(revoke);
      path = await service!.download(
        widget.id,
        publication: widget.publication,
      );
      if (!mounted || op!.closed) {
        if (path != null) await service!.release(path!);
        return;
      }
      controller = PdfControllerPinch(document: PdfDocument.openFile(path!));
      setState(() {
        loading = false;
        failure = null;
      });
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          failure = ApiFailure.from(e);
          loading = false;
        });
      }
    }
  }

  void revoke() {
    controller?.dispose();
    controller = null;
    if (mounted) {
      setState(() {
        loading = false;
        failure = const ApiFailure(
          'Document access ended. Return to the workspace to continue.',
        );
      });
    }
  }

  @override
  void dispose() {
    op?.cleanup.remove(revoke);
    op?.accessLost.remove(revoke);
    service?.cancel(key);
    controller?.dispose();
    if (path != null) unawaited(service!.release(path!));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(Icons.picture_as_pdf_outlined),
            const Text('Private document'),
            IconButton(
              tooltip: 'Previous page',
              onPressed: controller == null || page <= 1
                  ? null
                  : () => controller!.previousPage(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                    ),
              icon: const Icon(Icons.chevron_left),
            ),
            Text('Page $page of $pages'),
            IconButton(
              tooltip: 'Next page',
              onPressed: controller == null || page >= pages
                  ? null
                  : () => controller!.nextPage(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                    ),
              icon: const Icon(Icons.chevron_right),
            ),
            TextButton(
              onPressed: controller == null
                  ? null
                  : () async {
                      final text = TextEditingController(text: '$page');
                      final target = await showDialog<int>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('Go to page'),
                          content: TextField(
                            controller: text,
                            keyboardType: TextInputType.number,
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(
                                context,
                                int.tryParse(text.text),
                              ),
                              child: const Text('Go'),
                            ),
                          ],
                        ),
                      );
                      text.dispose();
                      if (target != null &&
                          target >= 1 &&
                          target <= pages &&
                          controller != null) {
                        controller!.animateToPage(
                          pageNumber: target,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                        );
                      }
                    },
              child: const Text('Go to page'),
            ),
          ],
        ),
      ),
      if (loading) const LinearProgressIndicator(),
      if (failure != null)
        Padding(
          padding: const EdgeInsets.all(20),
          child: FailureNotice(failure!),
        ),
      Expanded(
        child: controller == null
            ? const Center(child: Text('Preparing secure PDF preview…'))
            : PdfViewPinch(
                controller: controller!,
                onPageChanged: (value) {
                  if (mounted) setState(() => page = value);
                },
                onDocumentLoaded: (document) {
                  if (mounted) setState(() => pages = document.pagesCount);
                },
                onDocumentError: (_) {
                  if (mounted) {
                    setState(
                      () => failure = const ApiFailure(
                        'This generated PDF could not be opened.',
                      ),
                    );
                  }
                },
                scrollDirection: Axis.vertical,
              ),
      ),
    ],
  );
}
