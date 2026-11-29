import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/state.dart';
import '../../data/models.dart';
import 'common.dart';

/// Veri yüklenene kadar bekleme, hata olursa tekrar dene gösterir.
class DataView extends ConsumerWidget {
  const DataView({super.key, required this.builder});

  final Widget Function(BuildContext context, WidgetRef ref, FinanceData data) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(financeProvider);
    final data = async.value;
    if (data != null) return builder(context, ref, data);
    if (async.hasError) {
      return EmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Veriler yüklenemedi',
        message: '${async.error}',
        action: FilledButton(onPressed: () => ref.invalidate(financeProvider), child: const Text('Tekrar dene')),
      );
    }
    return const Center(child: CircularProgressIndicator());
  }
}
