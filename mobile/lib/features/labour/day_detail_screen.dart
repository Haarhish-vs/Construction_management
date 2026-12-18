import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../core/errors/api_exception.dart';
import '../../core/network/connection.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/cached_data_view.dart';
import '../customers/pickers.dart';
import '../expenses/expense_models.dart' show Account;
import '../expenses/expense_providers.dart';
import '../plots/plot_widgets.dart';
import '../suppliers/supplier_models.dart' show methodLabels;
import 'labour_models.dart';
import 'labour_providers.dart';
import 'labour_widgets.dart';

/// One attendance day: who was marked, the wages, and what was paid. A draft can be edited, posted or discarded; a
/// posted day can be paid, or cancelled (which is how a mistake is corrected: cancel, then mark the day again).
class DayDetailScreen extends ConsumerStatefulWidget {
  const DayDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<DayDetailScreen> createState() => _DayDetailScreenState();
}

class _DayDetailScreenState extends ConsumerState<DayDetailScreen> {
  String? _busy;
  ApiException? _failure;
  String? _key;
  String? _keyPayload;

  String _keyFor(String action, Object? payload) {
    final text = '$action ${jsonEncode(payload)}';
    if (_key == null || _keyPayload != text) {
      _key = newRequestKey();
      _keyPayload = text;
    }
    return _key!;
  }

  Future<void> _run(String name, Future<void> Function() work, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = name;
      _failure = null;
    });
    try {
      await work();
      _key = null;
      if (!mounted) return;
      await labourChanged(ref);
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on ApiException catch (error) {
      // A refusal means nothing was saved, so the next try is a new action.
      if (error.status != null) _key = null;
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// The accounts come from the provider the screen watches, so they stay loaded while the sheet is open.
  Future<Account?> _account() async {
    final options = ref.read(expenseOptionsProvider).value?.data;
    if (options == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('The accounts are still loading. Try again.')));
      return null;
    }
    return pickAccount(context, options.accounts);
  }

  Future<void> _post(LabourDay day) async {
    Account? account;
    if (day.row.paymentTerms == 'paid_now' && day.row.total != '0.00') {
      account = await _account();
      if (account == null || !mounted) return;
    }
    final body = <String, Object?>{'accountId': ?account?.id, if (account?.type == 'bank') 'paymentMethod': 'bank'};
    await _run('post', () async {
      await ref.read(labourApiProvider).postDay(widget.id, body, _keyFor('post', body));
    }, 'Attendance posted');
  }

  Future<void> _payDay(LabourDay day) async {
    final account = await _account();
    if (account == null || !mounted) return;
    final yes = await confirm(
      context,
      title: 'Pay the whole day?',
      body: '${formatMoney(day.row.total)} is paid to everyone on ${formatDate(day.row.date)} from ${account.name}.',
      action: 'Pay',
    );
    if (!yes || !mounted) return;
    final body = <String, Object?>{
      'dayId': day.row.id,
      'accountId': account.id,
      if (account.type == 'bank') 'paymentMethod': 'bank',
    };
    await _run('pay', () async {
      await ref.read(labourApiProvider).pay(body, _keyFor('pay', body));
    }, 'Wages paid');
  }

  Future<void> _cancel(LabourDay day) async {
    final yes = await confirm(
      context,
      title: 'Cancel this day?',
      body: day.row.paymentTerms == 'paid_now'
          ? 'The attendance stops counting and the wages go back to the account. Mark the day again to correct it.'
          : 'The attendance stops counting. Mark the day again to correct it.',
      action: 'Cancel day',
      dismiss: 'Keep day',
    );
    if (!yes || !mounted) return;
    await _run('cancel', () async {
      await ref.read(labourApiProvider).cancelDay(widget.id, _keyFor('cancel', null));
    }, 'Day cancelled');
  }

  Future<void> _discard() async {
    final yes = await confirm(
      context,
      title: 'Discard this draft?',
      body: 'The draft is deleted. Nothing was posted, so no wages are affected.',
      action: 'Discard',
      dismiss: 'Keep draft',
    );
    if (!yes || !mounted) return;
    final router = GoRouter.of(context);
    await _run('discard', () => ref.read(labourApiProvider).discardDay(widget.id), 'Draft discarded');
    if (_failure == null && mounted) router.go('/parties/labour');
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(dayProvider(widget.id));
    ref.watch(expenseOptionsProvider);
    final online = ref.watch(isOnlineProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(value.value?.data.row.number ?? 'Attendance day')),
      body: CachedDataView<LabourDay>(
        value: value,
        online: online,
        onRefresh: () {
          ref.read(connectionProvider.notifier).check();
          ref.invalidate(dayProvider(widget.id));
        },
        builder: (context, day) {
          final row = day.row;
          Widget info(String label, String? v) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: Text(label, style: text.bodySmall)),
                Expanded(
                  flex: 3,
                  child: Text(v ?? 'Not set', textAlign: TextAlign.end, style: text.titleSmall),
                ),
              ],
            ),
          );
          final payable = row.isPosted && row.paid == '0.00' && row.total != '0.00';
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(formatMoney(row.total), style: text.headlineSmall)),
                        StatusPill(row.status, dayStatusLabels),
                      ],
                    ),
                    const SizedBox(height: 8),
                    info('Date', formatDate(row.date)),
                    info('Plot', row.plotName),
                    info('Kind', row.category),
                    info('Wages', termLabels[row.paymentTerms] ?? row.paymentTerms),
                    if (row.isPosted) info('Paid', formatMoney(row.paid)),
                    if (row.isPosted) info('Unpaid', formatMoney(row.unpaid)),
                    info('Attendance', row.counts),
                    if (row.description.isNotEmpty) info('Description', row.description),
                    if (day.notes != null) info('Notes', day.notes),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 20, bottom: 8),
                child: Text('Workers', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              for (final line in day.lines) ...[
                AppCard(
                  onTap: () => context.push('/parties/labour/workers/${line.workerId}'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(line.name, style: text.titleSmall)),
                          Text(formatMoney(line.wage), style: text.titleSmall),
                        ],
                      ),
                      Text(
                        [
                          attendanceLabels[line.status] ?? line.status,
                          if (row.isPosted && line.status != 'absent')
                            line.unpaid == '0.00' ? 'Paid' : 'Unpaid ${formatMoney(line.unpaid)}',
                          ?line.notes,
                        ].join(' · '),
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (day.payments.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.only(top: 12, bottom: 8),
                  child: Text('Wage payments', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                for (final p in day.payments) ...[
                  AppCard(
                    onTap: () => context.push('/parties/labour/payments/${p.id}'),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${formatDate(p.date)} · ${p.workerName ?? 'Whole day'}', style: text.titleSmall),
                              Text('${p.accountName} · ${methodLabels[p.method] ?? p.method}', style: text.bodySmall),
                            ],
                          ),
                        ),
                        Text(formatMoney(p.amount), style: text.titleSmall),
                        if (p.status != 'posted') ...[
                          const SizedBox(width: 8),
                          StatusPill(p.status, wagePaymentStatusLabels),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
              if (_failure != null) ...[
                const SizedBox(height: 12),
                Text(_failure!.message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              if (!online) const OfflineNote(),
              if (row.isDraft) ...[
                AppButton(
                  label: 'Post attendance',
                  loading: _busy == 'post',
                  onPressed: online && _busy == null ? () => _post(day) : null,
                ),
                const SizedBox(height: 8),
                AppButton.secondary(
                  label: 'Edit draft',
                  onPressed: online ? () => context.push('/parties/labour/attendance/${row.id}') : null,
                ),
                const SizedBox(height: 8),
                AppButton.secondary(
                  label: 'Discard draft',
                  loading: _busy == 'discard',
                  onPressed: online && _busy == null ? _discard : null,
                ),
              ],
              if (row.isPosted) ...[
                if (payable && row.paymentTerms == 'pay_later') ...[
                  AppButton(
                    label: 'Pay the whole day',
                    loading: _busy == 'pay',
                    onPressed: online && _busy == null ? () => _payDay(day) : null,
                  ),
                  const SizedBox(height: 8),
                ],
                AppButton.secondary(
                  label: 'Cancel day',
                  loading: _busy == 'cancel',
                  onPressed: online && _busy == null ? () => _cancel(day) : null,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
