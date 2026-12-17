import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/repositories/cached_repository.dart';
import '../theme/app_colors.dart';
import 'app_loader.dart';
import 'error_view.dart';

String formatSyncTime(DateTime time) => DateFormat('d MMM yyyy, h:mm a').format(time.toLocal());

/// Says whether what is on screen is current or a saved copy, and from when.
class SyncStatusBar extends StatefulWidget {
  const SyncStatusBar({super.key, required this.snapshot, required this.online, required this.onRefresh});

  final CacheSnapshot<Object?> snapshot;
  final bool online;
  final VoidCallback onRefresh;

  @override
  State<SyncStatusBar> createState() => _SyncStatusBarState();
}

class _SyncStatusBarState extends State<SyncStatusBar> {
  // "Up to date" wears off while the screen stays open.
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final live = snapshot.isLive(online: widget.online, now: DateTime.now());
    final time = formatSyncTime(snapshot.syncedAt);
    final text = live
        ? 'Up to date · $time'
        : snapshot.refreshing
        ? 'Updating… showing saved copy from $time'
        : snapshot.outdated
        ? 'Out of date · changed since $time'
        : 'Saved copy · last updated $time';
    final color = live ? AppColors.success : AppColors.warning;
    return Row(
      children: [
        Icon(live ? Icons.check_circle : Icons.history, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
        ),
        IconButton(
          onPressed: snapshot.refreshing ? null : widget.onRefresh,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh',
        ),
      ],
    );
  }
}

/// The standard body of a screen that reads cached data: status line, then [builder] with the data.
class CachedDataView<T> extends StatelessWidget {
  const CachedDataView({
    super.key,
    required this.value,
    required this.online,
    required this.onRefresh,
    required this.builder,
  });

  final AsyncValue<CacheSnapshot<T>> value;
  final bool online;
  final VoidCallback onRefresh;
  final Widget Function(BuildContext context, T data) builder;

  @override
  Widget build(BuildContext context) {
    // A failure with nothing saved, or a refusal, wins over anything shown before it.
    if (value.hasError && !value.isLoading) {
      return Center(
        child: ErrorView(error: value.error!, onRetry: onRefresh),
      );
    }
    final snapshot = value.value;
    if (snapshot == null) return const AppLoader();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SyncStatusBar(snapshot: snapshot, online: online, onRefresh: onRefresh),
        ),
        Expanded(child: builder(context, snapshot.data)),
      ],
    );
  }
}
