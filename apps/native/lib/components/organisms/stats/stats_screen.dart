import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:oewang/components/atoms/money_text.dart';
import 'package:oewang/components/organisms/stats/stats_view_model.dart';
import 'package:oewang/config/dependencies.dart';
import 'package:oewang/core/format/amount_format.dart';
import 'package:oewang/core/router/app_router.dart';
import 'package:oewang/core/theme/oewang_colors.dart';
import 'package:oewang/core/theme/oewang_palette.dart';
import 'package:oewang/core/theme/oewang_typography.dart';
import 'package:oewang/data/repositories/transactions_repository.dart';
import 'package:oewang/domain/models/budget_status.dart';
import 'package:oewang/domain/models/money.dart';
import 'package:oewang/domain/models/overview.dart';
import 'package:oewang/domain/models/transaction.dart';

/// Period the Stats header filters by (the "M / W / Y" button).
enum StatsPeriod {
  month('M'),
  week('W'),
  year('Y');

  const StatsPeriod(this.short);

  /// Single-letter label shown on the header button.
  final String short;

  String get label => switch (this) {
    StatsPeriod.month => 'Month',
    StatsPeriod.week => 'Week',
    StatsPeriod.year => 'Year',
  };
}

/// Inclusive `[from, to]` date range for [anchor] under [period].
({DateTime from, DateTime to}) rangeFor(DateTime anchor, StatsPeriod period) {
  switch (period) {
    case StatsPeriod.month:
      return (
        from: DateTime(anchor.year, anchor.month),
        to: DateTime(anchor.year, anchor.month + 1, 0),
      );
    case StatsPeriod.year:
      return (from: DateTime(anchor.year), to: DateTime(anchor.year, 12, 31));
    case StatsPeriod.week:
      // Monday-start week containing the anchor.
      final start = anchor.subtract(Duration(days: anchor.weekday - 1));
      final from = DateTime(start.year, start.month, start.day);
      return (from: from, to: from.add(const Duration(days: 6)));
  }
}

/// How much of [month] has passed on [now], for the Budget "Today" marker:
/// all of a past month, none (null) of a month still to come.
double? monthElapsed(DateTime month, DateTime now) {
  final viewed = DateTime(month.year, month.month);
  final current = DateTime(now.year, now.month);
  if (viewed.isAfter(current)) return null;
  if (viewed.isBefore(current)) return 1;
  return now.day / DateTime(now.year, now.month + 1, 0).day;
}

/// `GET /v1/overview` for an inclusive `(from, to)` range: the Stats and
/// Budget tabs' totals and category shares, all from the API (D27).
final _overviewProvider = FutureProvider.autoDispose
    .family<Overview, (DateTime, DateTime)>((ref, range) async {
      ref.watch(transactionsRevisionProvider);
      final res = await ref
          .watch(overviewRepositoryProvider)
          .overview(from: range.$1, to: range.$2);
      return res.fold((o) => o, (e) => throw e);
    });

/// The Note tab reads at most this many pages of [_notePageSize] rows.
const _maxNotePages = 20;
const _notePageSize = 100;

/// Every transaction in an inclusive `(from, to)` range, up to the page cap,
/// for the Note tab alone. `partial` is true when the cap cut the range
/// short. Rebuilt on the transactions revision.
// shortcut: notes are summed here (D27) because the API has no per-note
// totals; replace with that endpoint once it exists.
final _rangeTransactionsProvider = FutureProvider.autoDispose
    .family<({List<Transaction> rows, bool partial}), (DateTime, DateTime)>((
      ref,
      range,
    ) async {
      ref.watch(transactionsRevisionProvider);
      final repo = ref.watch(transactionsRepositoryProvider);
      final rows = <Transaction>[];
      for (var page = 1; page <= _maxNotePages; page++) {
        final res = await repo.list(
          TransactionsListQuery(
            from: range.$1,
            to: range.$2,
            page: page,
            limit: _notePageSize,
          ),
        );
        final batch = res.fold((txs) => txs, (e) => throw e);
        rows.addAll(batch);
        if (batch.length < _notePageSize) return (rows: rows, partial: false);
      }
      return (rows: rows, partial: true);
    });

/// The month's budgets, keyed so each month caches its own. Bumped with the
/// budgets revision so edits in Budget Setting reflect here. (The budget API
/// is monthly, so the Budget tab always uses the anchor month.)
final _budgetStatusProvider = FutureProvider.autoDispose
    .family<BudgetMonth, DateTime>((ref, month) async {
      ref.watch(budgetsRevisionProvider);
      final res = await ref
          .watch(budgetsRepositoryProvider)
          .status(month: month.month, year: month.year);
      return res.fold((m) => m, (e) => throw e);
    });

/// IMG_1834 — Stats tab.
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  static const _topLabels = ['Stats', 'Budget', 'Note'];
  int _topIndex = 0;
  bool _incomeMode = false;
  StatsPeriod _period = StatsPeriod.month;
  // Day-granular reference; the period nav steps it by the active unit.
  DateTime _anchor = DateTime.now();

  static const _chartPalette = <Color>[
    OewangColors.coral,
    Color(0xFFFFA630),
    Color(0xFFFFD23F),
    Color(0xFF60A5FA),
    Color(0xFFA78BFA),
    Color(0xFF7DD3A1),
  ];

  void _step(int dir) {
    setState(() {
      _anchor = switch (_period) {
        StatsPeriod.month => DateTime(_anchor.year, _anchor.month + dir),
        StatsPeriod.year => DateTime(_anchor.year + dir),
        StatsPeriod.week => _anchor.add(Duration(days: 7 * dir)),
      };
    });
  }

  String _periodLabel() {
    final r = rangeFor(_anchor, _period);
    return switch (_period) {
      StatsPeriod.month => DateFormat('MMM yyyy').format(r.from),
      StatsPeriod.year => DateFormat('yyyy').format(r.from),
      StatsPeriod.week =>
        '${DateFormat('d MMM').format(r.from)} – '
            '${DateFormat('d MMM yyyy').format(r.to)}',
    };
  }

  Future<void> _pickPeriod() async {
    final picked = await showModalBottomSheet<StatsPeriod>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheet) {
        final palette = sheet.palette;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Options card.
                ColoredBox(
                  color: palette.background,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final p in StatsPeriod.values) ...[
                        if (p != StatsPeriod.values.first)
                          Divider(height: 1, color: palette.border),
                        ListTile(
                          title: Text(p.label),
                          trailing: p == _period
                              ? const Icon(
                                  CupertinoIcons.checkmark,
                                  color: OewangColors.coral,
                                )
                              : null,
                          onTap: () => Navigator.of(sheet).pop(p),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                // Cancel button.
                InkWell(
                  onTap: () => Navigator.of(sheet).pop(),
                  child: Container(
                    width: double.infinity,
                    color: palette.background,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    alignment: Alignment.center,
                    child: Text(
                      'Cancel',
                      style: OewangFonts.sans(
                        color: palette.foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null) setState(() => _period = picked);
  }

  @override
  Widget build(BuildContext context) {
    final range = rangeFor(_anchor, _period);
    final key = (range.from, range.to);
    final overview = ref.watch(_overviewProvider(key));
    final palette = context.palette;
    List<StatsSlice> slices(Overview o) =>
        slicesFrom(_incomeMode ? o.incomeCategories : o.expenseCategories);

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TopPills(
              labels: _topLabels,
              currentIndex: _topIndex,
              onSelect: (i) => setState(() => _topIndex = i),
              periodShort: _period.short,
              onTapPeriod: _pickPeriod,
            ),
            _PeriodBar(
              label: _periodLabel(),
              onPrev: () => _step(-1),
              onNext: () => _step(1),
            ),
            _ModeToggle(
              incomeMode: _incomeMode,
              onChanged: (v) => setState(() => _incomeMode = v),
              totalMoney: overview.maybeWhen(
                data: (o) => _incomeMode ? o.income : o.expense,
                orElse: Money.zero,
              ),
            ),
            Divider(height: 1, color: palette.border),
            Expanded(
              child: switch (_topIndex) {
                0 => overview.when(
                  data: (o) => _StatsBody(
                    slices: slices(o),
                    chartPalette: _chartPalette,
                  ),
                  loading: _loading,
                  error: _error,
                ),
                1 => overview.when(
                  data: (o) => _BudgetBody(
                    month: DateTime(_anchor.year, _anchor.month),
                    statusAsync: ref.watch(
                      _budgetStatusProvider(
                        DateTime(_anchor.year, _anchor.month),
                      ),
                    ),
                    slices: slices(o),
                  ),
                  loading: _loading,
                  error: _error,
                ),
                _ =>
                  ref
                      .watch(_rangeTransactionsProvider(key))
                      .when(
                        data: (range) => _NoteBody(
                          partial: range.partial,
                          rows: aggregateNotes(
                            transactions: range.rows,
                            incomeMode: _incomeMode,
                            currency:
                                ref
                                    .watch(currentWorkspaceProvider)
                                    .valueOrNull
                                    ?.currencyCode ??
                                '',
                          ),
                        ),
                        loading: _loading,
                        error: _error,
                      ),
              },
            ),
          ],
        ),
      ),
    );
  }

  static Widget _loading() => const Center(child: CircularProgressIndicator());

  static Widget _error(Object e, StackTrace _) =>
      _ErrorView(message: e.toString());
}

class _TopPills extends StatelessWidget {
  const _TopPills({
    required this.labels,
    required this.currentIndex,
    required this.onSelect,
    required this.periodShort,
    required this.onTapPeriod,
  });

  final List<String> labels;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final String periodShort;
  final VoidCallback onTapPeriod;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(2),
              color: palette.card,
              child: Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Expanded(
                      child: GestureDetector(
                        onTap: () => onSelect(i),
                        child: Container(
                          height: 32,
                          alignment: Alignment.center,
                          color: i == currentIndex
                              ? palette.primary
                              : Colors.transparent,
                          child: Text(
                            labels[i],
                            style: OewangFonts.sans(
                              color: i == currentIndex
                                  ? palette.primaryForeground
                                  : palette.mutedForeground,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onTapPeriod,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: palette.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    periodShort,
                    style: OewangFonts.sans(
                      color: palette.foreground,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    CupertinoIcons.chevron_down,
                    size: 18,
                    color: palette.foreground,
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

/// `< period label >` bar — like MonthPickerBar but renders an arbitrary label
/// (month / week range / year) for the Stats period filter.
class _PeriodBar extends StatelessWidget {
  const _PeriodBar({
    required this.label,
    required this.onPrev,
    required this.onNext,
  });

  final String label;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final fg = context.palette.foreground;
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          IconButton(
            onPressed: onPrev,
            icon: Icon(CupertinoIcons.chevron_left, color: fg),
          ),
          Expanded(
            child: Center(
              child: Text(
                label,
                style: OewangFonts.sans(
                  color: fg,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onNext,
            icon: Icon(CupertinoIcons.chevron_right, color: fg),
          ),
        ],
      ),
    );
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.incomeMode,
    required this.onChanged,
    required this.totalMoney,
  });

  final bool incomeMode;
  final ValueChanged<bool> onChanged;
  final Money totalMoney;

  @override
  Widget build(BuildContext context) {
    final tx = Theme.of(context).extension<TransactionColors>()!;
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(true),
              child: Column(
                children: [
                  Text(
                    incomeMode ? 'Income ${totalMoney.format()}' : 'Income',
                    style: OewangFonts.sans(
                      color: incomeMode ? tx.income : palette.mutedForeground,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 2,
                    color: incomeMode ? tx.income : Colors.transparent,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(false),
              child: Column(
                children: [
                  Text(
                    incomeMode ? 'Exp.' : 'Exp. ${totalMoney.format()}',
                    style: OewangFonts.sans(
                      color: incomeMode ? palette.mutedForeground : tx.expense,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 2,
                    color: incomeMode ? Colors.transparent : tx.expense,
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

class _StatsBody extends StatefulWidget {
  const _StatsBody({required this.slices, required this.chartPalette});

  final List<StatsSlice> slices;
  final List<Color> chartPalette;

  @override
  State<_StatsBody> createState() => _StatsBodyState();
}

class _StatsBodyState extends State<_StatsBody> {
  int? _selected;

  void _toggle(int? i) => setState(() => _selected = _selected == i ? null : i);

  @override
  void didUpdateWidget(covariant _StatsBody old) {
    super.didUpdateWidget(old);
    // Drop a stale selection when the data set changes (month/mode switch).
    if (_selected != null && _selected! >= widget.slices.length) {
      _selected = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final slices = widget.slices;
    if (slices.isEmpty) {
      return Center(
        child: Text(
          'No data for this month',
          style: OewangFonts.sans(color: palette.mutedForeground),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        SizedBox(
          height: 260,
          child: _Pie(
            slices: slices,
            chartPalette: widget.chartPalette,
            selectedIndex: _selected,
            onTouched: _toggle,
          ),
        ),
        const SizedBox(height: 12),
        Divider(height: 1, color: palette.border),
        for (var i = 0; i < slices.length; i++)
          _CategoryRow(
            slice: slices[i],
            color: widget.chartPalette[i % widget.chartPalette.length],
            selected: _selected == i,
            onTap: () => _toggle(i),
          ),
      ],
    );
  }
}

class _Pie extends StatelessWidget {
  const _Pie({
    required this.slices,
    required this.chartPalette,
    required this.selectedIndex,
    required this.onTouched,
  });
  final List<StatsSlice> slices;
  final List<Color> chartPalette;
  final int? selectedIndex;
  final ValueChanged<int?> onTouched;

  @override
  Widget build(BuildContext context) {
    return PieChart(
      PieChartData(
        sectionsSpace: 0,
        centerSpaceRadius: 0,
        startDegreeOffset: -90,
        pieTouchData: PieTouchData(
          touchCallback: (event, response) {
            // Select on tap-up only; ignore the stream of move/down events.
            if (event is! FlTapUpEvent) return;
            onTouched(response?.touchedSection?.touchedSectionIndex);
          },
        ),
        sections: [
          for (var i = 0; i < slices.length; i++)
            PieChartSectionData(
              // Slice size for drawing only.
              value: slices[i].percent,
              color: chartPalette[i % chartPalette.length],
              // Selected slice pops out and shows its share.
              radius: i == selectedIndex ? 114 : 100,
              title: i == selectedIndex ? '${slices[i].percent.round()}%' : '',
              titleStyle: OewangFonts.sans(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.slice,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final StatsSlice slice;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      child: Container(
        color: selected ? palette.muted : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              color: color,
              child: Text(
                '${slice.percent.round()}%',
                style: OewangFonts.sans(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                slice.label,
                style: OewangFonts.sans(color: palette.foreground),
              ),
            ),
            MoneyText(amount: slice.amount, color: palette.foreground),
          ],
        ),
      ),
    );
  }
}

// ── Note tab ─────────────────────────────────────────────────────────────────

/// Note tab — transactions grouped by note (`name`) with a count + summed
/// amount, sorted by count then amount.
class _NoteBody extends StatelessWidget {
  const _NoteBody({required this.rows, this.partial = false});
  final List<NoteRow> rows;

  /// The range held more rows than the tab reads, so the totals are short.
  final bool partial;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (rows.isEmpty) {
      return Center(
        child: Text(
          'No data for this month',
          style: OewangFonts.sans(color: palette.mutedForeground),
        ),
      );
    }
    return Column(
      children: [
        if (partial)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Partial: only the first '
              '${_maxNotePages * _notePageSize} transactions are counted.',
              style: OewangFonts.sans(
                color: palette.mutedForeground,
                fontSize: 13,
              ),
            ),
          ),
        // Column header: Note · count (sorted desc) · Amount.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Note',
                  style: OewangFonts.sans(color: palette.mutedForeground),
                ),
              ),
              const Icon(
                CupertinoIcons.sort_down,
                size: 18,
                color: OewangColors.coral,
              ),
              Expanded(
                child: Text(
                  'Amount',
                  textAlign: TextAlign.right,
                  style: OewangFonts.sans(color: palette.mutedForeground),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) =>
                Divider(height: 1, color: palette.border),
            itemBuilder: (context, i) => _NoteRowTile(row: rows[i]),
          ),
        ),
      ],
    );
  }
}

class _NoteRowTile extends StatelessWidget {
  const _NoteRowTile({required this.row});
  final NoteRow row;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(
              row.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OewangFonts.sans(color: palette.foreground),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              '${row.count}',
              textAlign: TextAlign.center,
              style: OewangFonts.sans(color: palette.mutedForeground),
            ),
          ),
          Expanded(
            flex: 4,
            child: MoneyText(
              amount: row.amount,
              color: palette.foreground,
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Budget tab ───────────────────────────────────────────────────────────────

/// Budget tab — monthly budget summary (remaining + progress) over the
/// per-category spending list for the active mode.
class _BudgetBody extends StatelessWidget {
  const _BudgetBody({
    required this.month,
    required this.statusAsync,
    required this.slices,
  });

  final DateTime month;
  final AsyncValue<BudgetMonth> statusAsync;
  final List<StatsSlice> slices;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (statusAsync case AsyncError(:final error)) {
      return _ErrorView(message: error.toString());
    }
    final totals = statusAsync.valueOrNull?.totals ?? BudgetTotals.zero();
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _BudgetHeader(month: month, totals: totals),
        Container(height: 8, color: palette.muted),
        for (var i = 0; i < slices.length; i++)
          _BudgetSpendRow(slice: slices[i]),
      ],
    );
  }
}

class _BudgetHeader extends StatelessWidget {
  const _BudgetHeader({required this.month, required this.totals});
  final DateTime month;
  final BudgetTotals totals;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final remaining = totals.remaining;
    final todayFrac = monthElapsed(month, DateTime.now());
    // A bar length from the API's percent, not money.
    final spentFrac = (totals.percent / 100).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Remaining (Monthly)',
                      style: OewangFonts.sans(
                        color: palette.mutedForeground,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    MoneyText(
                      amount: remaining,
                      color: palette.foreground,
                      fontSize: 26,
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => context.push(AppRoutes.budgetSettings),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  color: palette.muted,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Budget Setting',
                        style: OewangFonts.sans(color: palette.foreground),
                      ),
                      Icon(
                        CupertinoIcons.chevron_right,
                        size: 18,
                        color: palette.mutedForeground,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          _MonthlyBar(
            spentFrac: spentFrac,
            todayFrac: todayFrac,
            percent: totals.percent,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  AmountFormat.number(totals.totalBudget.amount, decimals: 2),
                  style: OewangFonts.currency(color: palette.foreground),
                ),
              ),
              Expanded(
                child: Text(
                  AmountFormat.number(totals.totalSpent.amount, decimals: 2),
                  textAlign: TextAlign.center,
                  style: OewangFonts.currency(color: OewangColors.blue),
                ),
              ),
              Expanded(
                child: Text(
                  AmountFormat.number(remaining.amount, decimals: 2),
                  textAlign: TextAlign.right,
                  style: OewangFonts.currency(color: palette.foreground),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The grey track with a spent fill, a "Today" marker bubble, and the percent.
class _MonthlyBar extends StatelessWidget {
  const _MonthlyBar({
    required this.spentFrac,
    required this.todayFrac,
    required this.percent,
  });

  final double spentFrac;

  /// Null hides the "Today" marker (a month still to come).
  final double? todayFrac;
  final int percent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        SizedBox(
          width: 60,
          child: Text(
            'Monthly',
            style: OewangFonts.sans(
              color: palette.mutedForeground,
              fontSize: 13,
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) => SizedBox(
              height: 28,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Track + spent fill.
                  Positioned.fill(
                    top: 10,
                    child: Container(
                      color: palette.muted,
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: spentFrac,
                        child: Container(color: OewangColors.coral),
                      ),
                    ),
                  ),
                  // "Today" bubble pinned at the elapsed fraction.
                  if (todayFrac case final frac?)
                    Positioned(
                      left: (c.maxWidth * frac - 22).clamp(
                        0.0,
                        c.maxWidth - 44,
                      ),
                      top: -2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        color: palette.mutedForeground,
                        child: Text(
                          'Today',
                          style: OewangFonts.sans(
                            color: palette.background,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '$percent%',
            textAlign: TextAlign.right,
            style: OewangFonts.sans(color: palette.foreground),
          ),
        ),
      ],
    );
  }
}

/// A category spend row in the Budget tab: emoji+label (label already carries
/// the emoji from the API) + amount, no `Rp` prefix.
class _BudgetSpendRow extends StatelessWidget {
  const _BudgetSpendRow({required this.slice});
  final StatsSlice slice;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              slice.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OewangFonts.sans(color: palette.foreground),
            ),
          ),
          Text(
            AmountFormat.number(slice.amount.amount, decimals: 2),
            style: OewangFonts.currency(color: palette.foreground),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: OewangFonts.sans(color: OewangColors.coral),
      ),
    ),
  );
}
