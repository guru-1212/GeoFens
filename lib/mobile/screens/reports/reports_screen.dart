import 'dart:io';

import 'package:excel/excel.dart' as xls;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/models/work_session.dart';
import '../../data/format.dart';
import '../../data/location_category.dart';
import '../../data/mock_store.dart';
import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';

enum _Preset { today, week, month, custom }

/// One day's row in the timesheet report.
typedef _DayRow = ({
  int sr,
  DateTime date,
  String day,
  bool weekend,
  int entries,
  int exits,
  DateTime? firstIn,
  DateTime? lastOut,
  Duration total,
  Duration overtime,
  String status,
});

/// Standard workday used for the overtime column (weekends have no target, so
/// all weekend hours count as overtime).
const _dailyTarget = Duration(hours: 8);

String _hhmm(Duration d) =>
    '${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}';

/// Filter → per-day timesheet table with PDF / CSV / Excel export.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  _Preset _preset = _Preset.week;
  DateTimeRange? _custom;
  String? _locationId; // null = all places
  bool _workedOnly = false;
  bool _busy = false;

  (DateTime, DateTime) _range(MockStore store) {
    final now = store.now;
    final day = DateTime(now.year, now.month, now.day);
    switch (_preset) {
      case _Preset.today:
        return (day, day.add(const Duration(days: 1)));
      case _Preset.week:
        final start = day.subtract(Duration(days: now.weekday - 1));
        return (start, start.add(const Duration(days: 7)));
      case _Preset.month:
        return (DateTime(now.year, now.month), DateTime(now.year, now.month + 1));
      case _Preset.custom:
        final r = _custom ?? DateTimeRange(start: day, end: day);
        return (
          DateTime(r.start.year, r.start.month, r.start.day),
          DateTime(r.end.year, r.end.month, r.end.day)
              .add(const Duration(days: 1)),
        );
    }
  }

  String _label(DateTime from, DateTime to) {
    final f = DateFormat('d MMM');
    final last = to.subtract(const Duration(days: 1));
    return from == last ? f.format(from) : '${f.format(from)} – ${f.format(last)}';
  }

  /// Builds one row per day in [from, to), computing entry/exit counts, first-in
  /// / last-out, total and overtime from the (already in-memory) [sessions].
  List<_DayRow> _buildRows(
      DateTime from, DateTime to, List<WorkSession> sessions, DateTime now) {
    final rows = <_DayRow>[];
    var sr = 1;
    for (var d = from; d.isBefore(to); d = d.add(const Duration(days: 1))) {
      final day = DateTime(d.year, d.month, d.day);
      final next = day.add(const Duration(days: 1));
      final weekend = day.weekday >= 6;

      var entries = 0, exits = 0;
      var total = Duration.zero;
      DateTime? firstIn, lastOut;
      for (final s in sessions) {
        final ci = s.clockIn;
        if (!ci.isBefore(day) && ci.isBefore(next)) {
          entries++;
          total += s.durationAsOf(now);
          if (firstIn == null || ci.isBefore(firstIn)) firstIn = ci;
        }
        final co = s.clockOut;
        if (co != null && !co.isBefore(day) && co.isBefore(next)) {
          exits++;
          if (lastOut == null || co.isAfter(lastOut)) lastOut = co;
        }
      }

      final target = weekend ? Duration.zero : _dailyTarget;
      final overtime = total > target ? total - target : Duration.zero;
      final status = total > Duration.zero
          ? 'Present'
          : weekend
              ? 'Weekend'
              : 'Absent';

      rows.add((
        sr: sr++,
        date: day,
        day: DateFormat('EEE').format(day),
        weekend: weekend,
        entries: entries,
        exits: exits,
        firstIn: firstIn,
        lastOut: lastOut,
        total: total,
        overtime: overtime,
        status: status,
      ));
    }
    return _workedOnly
        ? rows.where((r) => r.total > Duration.zero).toList()
        : rows;
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<MockStore>();
    final scheme = Theme.of(context).colorScheme;
    final (from, to) = _range(store);

    var sessions = store.sessionsInRange(from, to);
    if (_locationId != null) {
      sessions = sessions.where((s) => s.geofenceId == _locationId).toList();
    }
    final rows = _buildRows(from, to, sessions, store.now);

    final present = rows.where((r) => r.total > Duration.zero).length;
    final grand = rows.fold(Duration.zero, (a, r) => a + r.total);
    final grandOt = rows.fold(Duration.zero, (a, r) => a + r.overtime);
    final locName = _locationId == null
        ? 'All places'
        : store.locationById(_locationId!)?.name ?? 'All places';

    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: AuroraBackground(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<_Preset>(
              segments: const [
                ButtonSegment(value: _Preset.today, label: Text('Day')),
                ButtonSegment(value: _Preset.week, label: Text('Week')),
                ButtonSegment(value: _Preset.month, label: Text('Month')),
                ButtonSegment(value: _Preset.custom, label: Text('Custom')),
              ],
              selected: {_preset},
              onSelectionChanged: (s) async {
                final p = s.first;
                if (p == _Preset.custom) {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(store.now.year - 1),
                    lastDate: store.now,
                    initialDateRange: _custom,
                  );
                  if (picked == null) return;
                  setState(() {
                    _custom = picked;
                    _preset = p;
                  });
                } else {
                  setState(() => _preset = p);
                }
              },
            ),
            const SizedBox(height: 12),
            // Location filter.
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  PillChip(
                    label: 'All places',
                    selected: _locationId == null,
                    onTap: () => setState(() => _locationId = null),
                  ),
                  for (final l in store.locations)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: PillChip(
                        label: l.name,
                        emoji: l.category.emoji,
                        color: Color(l.color),
                        selected: _locationId == l.id,
                        onTap: () => setState(() => _locationId = l.id),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Summary.
            GlassCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MicroLabel('$locName · ${_label(from, to)}'),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(fmtDur(grand),
                          style: Theme.of(context).textTheme.displaySmall?.copyWith(
                              fontWeight: FontWeight.w800, color: scheme.primary)),
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('total',
                            style: TextStyle(color: scheme.onSurfaceVariant)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$present present day${present == 1 ? '' : 's'} · '
                    'overtime ${_hhmm(grandOt)}',
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const MicroLabel('Daily breakdown'),
                const Spacer(),
                Text('Worked days only',
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurfaceVariant)),
                Switch(
                  value: _workedOnly,
                  onChanged: (v) => setState(() => _workedOnly = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _TimesheetTable(rows: rows),
            const SizedBox(height: 20),
            const MicroLabel('Export'),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : () => _run(() => _exportPdf(rows, locName, from, to)),
                    icon: const Icon(Icons.picture_as_pdf_rounded),
                    label: const Text('PDF'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : () => _run(() => _exportCsv(rows, locName, from, to)),
                    icon: const Icon(Icons.grid_on_rounded),
                    label: const Text('CSV'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _busy ? null : () => _run(() => _exportExcel(rows, locName, from, to)),
                    icon: const Icon(Icons.table_chart_rounded),
                    label: const Text('Excel'),
                  ),
                ),
              ],
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _run(Future<void> Function() task) async {
    setState(() => _busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _stamp => DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
  String get _employee =>
      FirebaseAuth.instance.currentUser?.displayName ?? 'Employee';

  Future<File> _temp(String name) async {
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/$name');
  }

  Future<void> _share(File f) =>
      Share.shareXFiles([XFile(f.path)], subject: 'GeoFens hours report');

  List<List<String>> _tableData(List<_DayRow> rows) => [
        for (final r in rows)
          [
            '${r.sr}',
            DateFormat('yyyy-MM-dd').format(r.date),
            r.day,
            '${r.entries}',
            '${r.exits}',
            r.firstIn == null ? '—' : fmtTime(r.firstIn!),
            r.lastOut == null ? '—' : fmtTime(r.lastOut!),
            _hhmm(r.total),
            _hhmm(r.overtime),
            r.status,
          ],
      ];

  List<String> _totalsRow(List<_DayRow> rows) {
    final e = rows.fold(0, (a, r) => a + r.entries);
    final x = rows.fold(0, (a, r) => a + r.exits);
    final t = rows.fold(Duration.zero, (a, r) => a + r.total);
    final o = rows.fold(Duration.zero, (a, r) => a + r.overtime);
    final present = rows.where((r) => r.total > Duration.zero).length;
    return ['', 'TOTAL', '', '$e', '$x', '', '', _hhmm(t), _hhmm(o),
      '$present/${rows.length}'];
  }

  static const _headers = [
    'SR.NO', 'Date', 'Day', 'Entry', 'Exit', 'First In', 'Last Out',
    'Total (HH:MM)', 'Overtime', 'Status'
  ];

  // ---------- CSV ----------
  Future<void> _exportCsv(
      List<_DayRow> rows, String loc, DateTime from, DateTime to) async {
    String esc(String v) => v.contains(',') ? '"$v"' : v;
    final b = StringBuffer()
      ..writeln('GeoFens hours report')
      ..writeln('Employee,${esc(_employee)}')
      ..writeln('Location,${esc(loc)}')
      ..writeln('Period,${esc(_label(from, to))}')
      ..writeln('Generated,${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}')
      ..writeln('')
      ..writeln(_headers.map(esc).join(','));
    for (final row in _tableData(rows)) {
      b.writeln(row.map(esc).join(','));
    }
    b.writeln(_totalsRow(rows).map(esc).join(','));
    final f = await _temp('geofens_report_$_stamp.csv');
    await f.writeAsString(b.toString());
    await _share(f);
  }

  // ---------- PDF ----------
  Future<void> _exportPdf(
      List<_DayRow> rows, String loc, DateTime from, DateTime to) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => [
          pw.Text('GeoFens — Hours Report',
              style:
                  pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.Text('Employee: $_employee'),
          pw.Text('Location: $loc'),
          pw.Text('Period: ${_label(from, to)}'),
          pw.Text(
              'Generated: ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}'),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            headers: _headers,
            data: [..._tableData(rows), _totalsRow(rows)],
            headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
            headerDecoration:
                const pw.BoxDecoration(color: PdfColor.fromInt(0xFF2962FF)),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            oddRowDecoration:
                const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF2F5FB)),
          ),
        ],
      ),
    );
    final f = await _temp('geofens_report_$_stamp.pdf');
    await f.writeAsBytes(await doc.save());
    await _share(f);
  }

  // ---------- Excel ----------
  Future<void> _exportExcel(
      List<_DayRow> rows, String loc, DateTime from, DateTime to) async {
    final excel = xls.Excel.createExcel();
    final sheet = excel[excel.getDefaultSheet()!];
    sheet.appendRow([xls.TextCellValue('GeoFens hours report')]);
    sheet.appendRow([xls.TextCellValue('Employee'), xls.TextCellValue(_employee)]);
    sheet.appendRow([xls.TextCellValue('Location'), xls.TextCellValue(loc)]);
    sheet.appendRow(
        [xls.TextCellValue('Period'), xls.TextCellValue(_label(from, to))]);
    sheet.appendRow([xls.TextCellValue('')]);
    sheet.appendRow([for (final h in _headers) xls.TextCellValue(h)]);
    for (final r in rows) {
      sheet.appendRow([
        xls.IntCellValue(r.sr),
        xls.TextCellValue(DateFormat('yyyy-MM-dd').format(r.date)),
        xls.TextCellValue(r.day),
        xls.IntCellValue(r.entries),
        xls.IntCellValue(r.exits),
        xls.TextCellValue(r.firstIn == null ? '—' : fmtTime(r.firstIn!)),
        xls.TextCellValue(r.lastOut == null ? '—' : fmtTime(r.lastOut!)),
        xls.TextCellValue(_hhmm(r.total)),
        xls.TextCellValue(_hhmm(r.overtime)),
        xls.TextCellValue(r.status),
      ]);
    }
    sheet.appendRow([for (final c in _totalsRow(rows)) xls.TextCellValue(c)]);
    final bytes = excel.encode();
    if (bytes == null) return;
    final f = await _temp('geofens_report_$_stamp.xlsx');
    await f.writeAsBytes(bytes);
    await _share(f);
  }
}

/// Horizontally scrollable timesheet table with weekend shading + status chips.
class _TimesheetTable extends StatelessWidget {
  const _TimesheetTable({required this.rows});

  final List<_DayRow> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (rows.isEmpty) {
      return const GlassCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(child: Text('No days in this range.')),
        ),
      );
    }

    Color statusColor(String s) => switch (s) {
          'Present' => const Color(0xFF00C853),
          'Absent' => const Color(0xFFEF4444),
          _ => scheme.onSurfaceVariant,
        };

    return GlassCard(
      padding: const EdgeInsets.all(6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 18,
          horizontalMargin: 12,
          headingRowHeight: 40,
          dataRowMinHeight: 40,
          dataRowMaxHeight: 46,
          headingTextStyle: TextStyle(
              fontWeight: FontWeight.w700, fontSize: 12, color: scheme.primary),
          columns: const [
            DataColumn(label: Text('SR')),
            DataColumn(label: Text('Date')),
            DataColumn(label: Text('Day')),
            DataColumn(label: Text('In'), numeric: true),
            DataColumn(label: Text('Out'), numeric: true),
            DataColumn(label: Text('First')),
            DataColumn(label: Text('Last')),
            DataColumn(label: Text('Total')),
            DataColumn(label: Text('OT')),
            DataColumn(label: Text('Status')),
          ],
          rows: [
            for (final r in rows)
              DataRow(
                color: r.weekend
                    ? WidgetStateProperty.all(
                        scheme.surfaceContainerHighest.withValues(alpha: 0.35))
                    : null,
                cells: [
                  DataCell(Text('${r.sr}')),
                  DataCell(Text(DateFormat('dd MMM').format(r.date))),
                  DataCell(Text(r.day)),
                  DataCell(Text('${r.entries}')),
                  DataCell(Text('${r.exits}')),
                  DataCell(Text(r.firstIn == null ? '—' : fmtTime(r.firstIn!))),
                  DataCell(Text(r.lastOut == null ? '—' : fmtTime(r.lastOut!))),
                  DataCell(Text(_hhmm(r.total),
                      style: const TextStyle(fontWeight: FontWeight.w700))),
                  DataCell(Text(_hhmm(r.overtime))),
                  DataCell(Text(r.status,
                      style: TextStyle(
                          color: statusColor(r.status),
                          fontWeight: FontWeight.w600))),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
