import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'performance.dart';

Future<void> openperformancebenchmark(BuildContext context) async {
  if (!Willbenchmarks.supported) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Performance benchmark'),
        content: const Text('Use the native iOS build. Browser Test Mode is not supported.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
        ],
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => const _PerformanceDialog(),
  );
}

class _PerformanceDialog extends StatefulWidget {
  const _PerformanceDialog();

  @override
  State<_PerformanceDialog> createState() => _PerformanceDialogState();
}

class _PerformanceDialogState extends State<_PerformanceDialog> {
  Map<String, dynamic>? _report;
  bool _running = false;
  bool _busy = true;
  String? _error;
  String _phase = 'editor';
  bool _copied = false;

  // No user content or document IDs are collected by the diagnostic.
  static const _phases = <String, String>{
    'baseline': 'Idle / baseline',
    'editor': 'Open / edit document',
    'recording': 'Recording',
    'transcription': 'Transcription',
    'post transcription': 'After transcription',
    'playback': 'Audio playback',
    'compression': 'Audio compression test',
    'sync': 'Synchronisation',
    'post sync': 'After synchronisation',
    'idle recovery': 'Idle / recovery',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final state = await Willbenchmarks.status();
      if (!mounted) return;
      setState(() {
        _running = state['running'] == true;
        final raw = state['report'];
        _report = raw is Map ? Map<String, dynamic>.from(raw) : null;
        _busy = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Profiler is unavailable. Check installation of the native iOS build.';
      });
    }
  }

  Future<void> _run(Future<void> Function() operation) async {
    setState(() { _busy = true; _error = null; _copied = false; });
    try {
      await operation();
    } catch (_) {
      if (mounted) setState(() => _error = 'Operation failed. Reopen the benchmark and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _mib(Object? value) =>
      value is num ? '${(value / 1048576).toStringAsFixed(1)} MiB' : 'Unavailable';
  String _seconds(Object? value) =>
      value is num ? '${value.toStringAsFixed(2)} s' : 'Unavailable';
  String _percent(Object? value) =>
      value is num ? '${value.toStringAsFixed(1)}%' : 'Unavailable';
  String _value(Object? value) => value?.toString() ?? 'Unavailable';

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(child: Text(value, textAlign: TextAlign.end)),
      ],
    ),
  );

  List<Widget> _summary(Map<String, dynamic> report) {
    final m = report['overall'] as Map? ?? const {};
    final phases = report['phases'] as List? ?? const [];
    return [
      if (report['interrupted'] == true)
        const Text('Previous session interrupted. This is the last saved checkpoint, not a complete result.'),
      _line('Device', _value(report['devicemodel'])),
      _line('Duration', _seconds(m['durationseconds'])),
      _line('Baseline footprint', _mib(m['firstfootprintbytes'])),
      _line('Sampled peak footprint', _mib(m['peakfootprintbytes'])),
      _line('Final footprint', _mib(m['lastfootprintbytes'])),
      _line('Difference from baseline', _mib(m['footprintdeltabytes'])),
      _line('Minimum available memory', _mib(m['minimumavailablebytes'])),
      _line('CPU time', _seconds(m['totalprocesscpuseconds'])),
      _line('CPU average (one core = 100%)', _percent(m['cpuaveragesinglecorepercent'])),
      _line('CPU sampled peak', _percent(m['cpupeaksinglecorepercent'])),
      _line('Peak thermal state', _value(m['peakthermal'])),
      _line('Final thermal state', _value(m['lastthermal'])),
      _line('Samples / gaps', '${_value(m['samples'])} / ${_value(m['samplinggaps'])}'),
      for (final item in phases)
        if (item is Map)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '${_value(item['name'])}: peak ${_mib((item['metrics'] as Map?)?['peakfootprintbytes'])}, '
              'end ${_mib((item['metrics'] as Map?)?['lastfootprintbytes'])}',
            ),
          ),
      const SizedBox(height: 12),
      const Text('CPU can exceed 100% across multiple cores. Peaks are sampled, not guaranteed maxima. Background suspension creates sampling gaps.'),
    ];
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Performance benchmark'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) ...[Text(_error!), const SizedBox(height: 8)],
            if (!_running)
              const Text('Start a session, use Will normally, then reopen this tool to stop and copy the report. No personal content is collected or uploaded.'),
            if (_running) ...[
              Text('Monitoring is active. You can close this menu and continue using Will.'),
              const SizedBox(height: 12),
              DropdownButton<String>(
                value: _phase,
                isExpanded: true,
                onChanged: _busy ? null : (v) { if (v != null) setState(() => _phase = v); },
                items: [
                  for (final e in _phases.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
              ),
              OutlinedButton(
                onPressed: _busy ? null : () => _run(() async {
                  if (!await Willbenchmarks.mark(_phase)) {
                    throw StateError('Checkpoint not saved');
                  }
                  if (mounted) Navigator.of(context).pop();
                }),
                child: const Text('Mark next phase'),
              ),
              TextButton(
                onPressed: _busy ? null : () => _run(_load),
                child: const Text('Refresh measurements'),
              ),
            ],
            if (_report != null) ...[
              const Divider(),
              ..._summary(_report!),
              OutlinedButton(
                onPressed: _busy || _running ? null : () => _run(() async {
                  await Clipboard.setData(ClipboardData(
                    text: const JsonEncoder.withIndent('  ').convert(_report),
                  ));
                  if (mounted) setState(() => _copied = true);
                }),
                child: Text(_copied ? 'Copied' : 'Copy JSON report'),
              ),
              if (!_running)
                TextButton(
                  onPressed: _busy ? null : () => _run(() async {
                    await Willbenchmarks.discardreport();
                    if (mounted) setState(() => _report = null);
                  }),
                  child: const Text('Clear report'),
                ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
      if (_running)
        FilledButton(
          onPressed: _busy ? null : () => _run(() async {
            final report = await Willbenchmarks.stop();
            if (mounted) setState(() { _report = report; _running = false; });
          }),
          child: const Text('Stop'),
        )
      else
        FilledButton(
          onPressed: _busy || _error != null ? null : () => _run(() async {
            await Willbenchmarks.start();
            if (mounted) Navigator.of(context).pop();
          }),
          child: const Text('Start'),
        ),
    ],
  );
}
