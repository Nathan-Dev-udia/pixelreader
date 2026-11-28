import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/services/cover_service.dart';
import '../../../models/book.dart';

/// Exibe a capa do PDF (página 1 renderizada em cache) ou uma capa estilizada
/// estilo Kindle enquanto a miniatura é gerada sob demanda.
class BookCover extends StatefulWidget {
  const BookCover({
    super.key,
    required this.book,
    this.onCoverResolved,
    this.borderRadius = 8,
    this.fit = BoxFit.contain,
    this.cacheWidth = 480,
  });

  final Book book;
  final ValueChanged<String>? onCoverResolved;
  final double borderRadius;
  final BoxFit fit;
  final int cacheWidth;

  @override
  State<BookCover> createState() => _BookCoverState();
}

class _BookCoverState extends State<BookCover> {
  String? _resolvedPath;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _syncCover();
  }

  @override
  void didUpdateWidget(covariant BookCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book.path != widget.book.path ||
        oldWidget.book.coverPath != widget.book.coverPath ||
        oldWidget.book.customCoverPath != widget.book.customCoverPath) {
      _requested = false;
      _syncCover();
    }
  }

  Future<void> _syncCover() async {
    final targetBookPath = widget.book.path;
    final customCover = widget.book.customCoverPath;
    if (customCover != null && customCover.isNotEmpty) {
      final customExists = await File(customCover).exists();
      if (!mounted || widget.book.path != targetBookPath) return;
      if (customExists) {
        if (_resolvedPath != customCover) {
          setState(() {
            _resolvedPath = customCover;
          });
        }
        return;
      }
    }

    final existing = widget.book.coverPath;

    if (existing != null && existing.isNotEmpty) {
      final exists = await File(existing).exists();
      if (!mounted || widget.book.path != targetBookPath) return;
      if (exists) {
        if (_resolvedPath != existing) {
          setState(() {
            _resolvedPath = existing;
          });
        }
        return;
      }
    }

    if (_resolvedPath != null && mounted) {
      setState(() {
        _resolvedPath = null;
      });
    }

    if (_requested) return;
    _requested = true;

    final generatedPath = await CoverService.instance.ensureCover(
      targetBookPath,
      existingCoverPath: existing,
    );
    if (!mounted || widget.book.path != targetBookPath) return;

    if (generatedPath != null) {
      setState(() {
        _resolvedPath = generatedPath;
      });
      if (widget.book.coverPath != generatedPath) {
        widget.onCoverResolved?.call(generatedPath);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final coverPath = _resolvedPath;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: colorScheme.outline.withValues(alpha: 0.55),
          width: 0.8,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius - 0.5),
        child: coverPath != null
            ? Image.file(
                File(coverPath),
                fit: widget.fit,
                cacheWidth: widget.cacheWidth,
                errorBuilder: (context, error, stackTrace) =>
                    _PlaceholderCover(
                      title: widget.book.title,
                      formatLabel: widget.book.formatLabel,
                    ),
              )
            : _PlaceholderCover(
                title: widget.book.title,
                formatLabel: widget.book.formatLabel,
              ),
      ),
    );
  }
}

class _PlaceholderCover extends StatelessWidget {
  const _PlaceholderCover({
    required this.title,
    required this.formatLabel,
  });

  final String title;
  final String formatLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF1A2233) : const Color(0xFFEAF0F7);
    final spineColor = isDark ? const Color(0xFF293650) : const Color(0xFFD3DFEE);
    final textColor = isDark ? const Color(0xFFDCE4F0) : const Color(0xFF14223B);

    return Container(
      color: bgColor,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(width: 6, color: spineColor),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: spineColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      formatLabel,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        color: textColor,
                      ),
                    ),
                  ),
                  Text(
                    title,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 12,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
