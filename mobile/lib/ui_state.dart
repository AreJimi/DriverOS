/// Shared async UI-state widgets: loading, empty, error, and content.
///
/// Every screen must handle loading, empty, offline/stale, and
/// recoverable-error states (SKILL.md section 8).
library;

import 'package:flutter/material.dart';

import 'api_client.dart';

/// A screen-level async state.
enum LoadState { loading, ready, empty, error }

/// Standard full-state placeholder for a screen body.
class StateView extends StatelessWidget {
  final LoadState state;
  final String loadingLabel;
  final String emptyLabel;
  final String errorLabel;
  final VoidCallback? onRetry;
  final Widget? content;

  const StateView({
    super.key,
    required this.state,
    this.loadingLabel = 'Loading…',
    this.emptyLabel = 'فعلاً چیزی برای نمایش نیست.',
    this.errorLabel = 'بارگذاری این بخش ممکن نشد.',
    this.onRetry,
    this.content,
  });

  @override
  Widget build(BuildContext context) {
    switch (state) {
      case LoadState.loading:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(loadingLabel),
            ],
          ),
        );
      case LoadState.empty:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.inbox_outlined,
                    size: 40, color: Theme.of(context).colorScheme.outline),
                const SizedBox(height: 12),
                Text(emptyLabel, textAlign: TextAlign.center),
              ],
            ),
          ),
        );
      case LoadState.error:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off_outlined,
                    size: 40, color: Theme.of(context).colorScheme.error),
                const SizedBox(height: 12),
                Text(errorLabel, textAlign: TextAlign.center),
                if (onRetry != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: onRetry,
                    child: const Text('تلاش دوباره'),
                  ),
                ],
              ],
            ),
          ),
        );
      case LoadState.ready:
        return content ?? const SizedBox.shrink();
    }
  }
}

/// Banner shown when data may be stale or partially unavailable.
class StaleDataBanner extends StatelessWidget {
  final String message;
  const StaleDataBanner({super.key, this.message = 'برخی اطلاعات ممکن است با تأخیر نمایش داده شوند یا در دسترس نباشند.'});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.info_outline,
                size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Map an [ApiException] to a respectful, actionable message.
///
/// The backend's `detail` is already written for drivers and is used
/// as-is when present (see [ApiException.message]); this fallback only
/// applies when no usable detail came back.
String messageForError(Object error) {
  if (error is ApiException) {
    if (error.message.trim().isNotEmpty) return error.message;
    switch (error.kind) {
      case ApiErrorKind.network:
        return 'You appear to be offline. Check your connection and try again.';
      case ApiErrorKind.unauthorized:
        return 'Your session has ended. Please sign in again.';
      case ApiErrorKind.forbidden:
        return 'You do not have access to this information.';
      case ApiErrorKind.notFound:
        return 'This information is not available yet.';
      case ApiErrorKind.rateLimited:
        return 'Too many attempts. Please wait a moment and try again.';
      case ApiErrorKind.server:
        return 'The service is temporarily unavailable. Please try again shortly.';
      case ApiErrorKind.unknown:
        return 'Something went wrong. Please try again.';
    }
  }
  return 'Something went wrong. Please try again.';
}
