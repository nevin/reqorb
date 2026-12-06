import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reqorb/bridge/engine.dart';
import 'package:reqorb/har/har_analysis.dart' show formatDuration;
import 'package:reqorb/response/response_view.dart' show formatSize;
import 'package:reqorb/shared/messages.dart';
import 'package:reqorb/shared/theme.dart';
import 'package:reqorb/src/rust/api/core.dart';

/// One of the two responses being compared, and what to call it.
class CompareSide {
  const CompareSide({
    required this.label,
    required this.response,
    this.method,
    this.url,
    this.cut = false,
  });

  /// Says where the response came from, such as `Previous response` or a
  /// time in the history.
  final String label;
  final Response response;
  final String? method;
  final String? url;

  /// Whether the body was kept only in part, as history keeps large ones.
  final bool cut;

  /// Whether only the start of the body is here to compare.
  bool get partial => cut || response.bodyFile != null;
}

/// Opens a comparison of [left], usually the earlier response, with [right].
Future<void> showComparison(
  BuildContext context,
  CompareSide left,
  CompareSide right,
  Indent indent,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => ComparePage(left: left, right: right, indent: indent),
  ),
);

/// Headers that differ from one response to the next whatever the server
/// does, hidden unless asked for.
const _noisyHeaders = {
  'date',
  'age',
  'expires',
  'last-modified',
  'etag',
  'x-request-id',
  'request-id',
  'x-correlation-id',
  'x-trace-id',
  'traceparent',
  'x-amzn-requestid',
  'x-amzn-trace-id',
  'x-amz-request-id',
  'x-amz-cf-id',
  'x-amz-cf-pop',
  'cf-ray',
  'x-runtime',
  'x-response-time',
  'server-timing',
  'x-served-by',
  'x-timer',
  'report-to',
  'nel',
  'set-cookie',
};

/// Two responses side by side: what changed in the body, value by value
/// for JSON, and in the headers.
class ComparePage extends StatefulWidget {
  const ComparePage({
    super.key,
    required this.left,
    required this.right,
    required this.indent,
  });

  final CompareSide left;
  final CompareSide right;
  final Indent indent;

  @override
  State<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends State<ComparePage> {
  late CompareSide _left = widget.left;
  late CompareSide _right = widget.right;
  Comparison? _comparison;
  String? _error;

  /// Counts comparisons, so that one overtaken by a swap is dropped.
  int _run = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comparison == null && _error == null && _run == 0) _compare();
  }

  Future<void> _compare() async {
    final run = ++_run;
    final engine = Engine.of(context);
    setState(() {
      _comparison = null;
      _error = null;
    });
    try {
      final comparison = await engine.compareResponses(
        left: _left.response,
        right: _right.response,
        indent: widget.indent,
      );
      if (mounted && run == _run) setState(() => _comparison = comparison);
    } catch (e) {
      if (mounted && run == _run) setState(() => _error = '$e');
    }
  }

  void _swap() {
    final left = _left;
    _left = _right;
    _right = left;
    _compare();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final comparison = _comparison;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Compare responses'),
          actions: [
            IconButton(
              key: const Key('compare-swap'),
              tooltip: 'Swap sides',
              icon: const Icon(Icons.swap_horiz),
              onPressed: _swap,
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: LayoutBuilder(
                builder: (context, box) {
                  final cards = [
                    _SideCard(side: _left, other: _right, mark: '−'),
                    _SideCard(side: _right, other: _left, mark: '+'),
                  ];
                  // Side by side when there is room, one above the other
                  // when there is not.
                  return box.maxWidth >= 640
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: cards[0]),
                            const SizedBox(width: 12),
                            Expanded(child: cards[1]),
                          ],
                        )
                      : Column(
                          children: [
                            cards[0],
                            const SizedBox(height: 8),
                            cards[1],
                          ],
                        );
                },
              ),
            ),
            if (comparison != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  _verdict(comparison),
                  key: const Key('compare-verdict'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
            if (_left.partial || _right.partial)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  'Only the start of a large body was kept, so only that '
                  'part is compared.',
                  key: const Key('compare-partial'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 4),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: Colors.transparent,
                tabs: [
                  Tab(
                    key: const Key('compare-changes-tab'),
                    text: comparison == null || !comparison.json
                        ? 'Changes'
                        : 'Changes (${comparison.changes.length + comparison.moreChanges})',
                  ),
                  const Tab(key: Key('compare-body-tab'), text: 'Body'),
                  Tab(
                    key: const Key('compare-headers-tab'),
                    text: comparison == null
                        ? 'Headers'
                        : 'Headers (${comparison.headers.where((h) => h.kind != DiffKind.same).length})',
                  ),
                ],
              ),
            ),
            Expanded(
              child: switch ((comparison, _error)) {
                (_, final String error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Could not compare the responses: $error',
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                ),
                (null, _) => const Center(child: CircularProgressIndicator()),
                (final Comparison comparison, _) => TabBarView(
                  children: [
                    _Changes(comparison: comparison),
                    _Lines(comparison: comparison),
                    _Headers(comparison: comparison),
                  ],
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  String _verdict(Comparison c) {
    if (c.sameBody) {
      return c.json
          ? 'The bodies hold the same values.'
          : 'The bodies are the same.';
    }
    if (c.json) {
      final n = c.changes.length + c.moreChanges;
      return '$n ${n == 1 ? 'value differs' : 'values differ'} in the body.';
    }
    if (c.lines.isEmpty) return 'The bodies differ.';
    final removed = c.lines.where((l) => l.kind == DiffKind.removed).length;
    final added = c.lines.where((l) => l.kind == DiffKind.added).length;
    return 'The bodies differ: $removed '
        '${removed == 1 ? 'line' : 'lines'} removed, $added added.';
  }
}

/// What one side is: where it came from, its status, time and size, with
/// what differs from the other side in bold.
class _SideCard extends StatelessWidget {
  const _SideCard({
    required this.side,
    required this.other,
    required this.mark,
  });

  final CompareSide side;
  final CompareSide other;

  /// `−` for the left side and `+` for the right, as the lines are marked.
  final String mark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = side.response;
    final o = other.response;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    TextStyle? fact(bool differs) => differs
        ? theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)
        : muted;
    final color = mark == '+' ? _addedColor(scheme) : _removedColor(scheme);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                mark,
                style: mono.copyWith(color: color, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  side.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          if (side.url case final url?)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Tooltip(
                message: url,
                child: Text(
                  '${side.method ?? ''} $url'.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mono.copyWith(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                    fontWeight: other.url != url ? FontWeight.w700 : null,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 14,
            children: [
              Text(
                '${r.status} ${r.statusText}'.trim(),
                style: fact(r.status != o.status)
                    ?.copyWith(color: statusColor(r.status, scheme)),
              ),
              Text(formatDuration(r.elapsedMs.toInt()), style: fact(false)),
              Text(
                formatSize(r.sizeBytes.toInt()),
                style: fact(r.sizeBytes != o.sizeBytes),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Color _addedColor(ColorScheme scheme) => statusColor(200, scheme);
Color _removedColor(ColorScheme scheme) => scheme.error;

/// The background of a line or value only on one side.
Color _tint(DiffKind kind, ColorScheme scheme) => switch (kind) {
  DiffKind.added => _addedColor(scheme).withValues(alpha: 0.12),
  DiffKind.removed => _removedColor(scheme).withValues(alpha: 0.12),
  DiffKind.changed => methodColor(
    'POST',
    scheme.brightness,
  ).withValues(alpha: 0.12),
  DiffKind.same => Colors.transparent,
};

/// Every value that differs between two JSON bodies, with its path.
class _Changes extends StatefulWidget {
  const _Changes({required this.comparison});

  final Comparison comparison;

  @override
  State<_Changes> createState() => _ChangesState();
}

class _ChangesState extends State<_Changes> {
  final _filter = TextEditingController();

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _copy(String path) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: path));
    notify(messenger, 'Copied $path');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = widget.comparison;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    if (!c.json) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            c.lines.isEmpty && !c.sameBody
                ? 'The bodies are binary, so only whether they are the same '
                      'can be told.'
                : 'Values are compared only when both bodies are JSON. The '
                      'Body tab shows the differences line by line.',
            key: const Key('compare-not-json'),
            textAlign: TextAlign.center,
            style: muted,
          ),
        ),
      );
    }
    if (c.changes.isEmpty) {
      return Center(
        child: Text(
          'No value differs.',
          key: const Key('compare-no-changes'),
          style: muted,
        ),
      );
    }
    final words = _filter.text.toLowerCase().split(' ')
      ..removeWhere((w) => w.isEmpty);
    final shown = [
      for (final change in c.changes)
        if (words.every(
          '${change.path} ${change.left} ${change.right}'
              .toLowerCase()
              .contains,
        ))
          change,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            key: const Key('compare-filter'),
            controller: _filter,
            autocorrect: false,
            style: theme.textTheme.bodySmall,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Filter by path or value',
              prefixIcon: const Icon(Icons.search, size: 16),
              prefixIconConstraints: const BoxConstraints(minWidth: 32),
              suffixText: shown.length == c.changes.length
                  ? null
                  : '${shown.length} of ${c.changes.length}',
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
            itemCount: shown.length + (c.moreChanges > 0 ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == shown.length) {
                return Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    'and ${c.moreChanges} more, which are not listed',
                    style: muted,
                  ),
                );
              }
              return _change(theme, i, shown[i]);
            },
          ),
        ),
      ],
    );
  }

  Widget _change(ThemeData theme, int index, JsonChange change) {
    final scheme = theme.colorScheme;
    final small = mono.copyWith(fontSize: 12);
    final (mark, color, what) = switch (change.kind) {
      DiffKind.added => ('+', _addedColor(scheme), 'Added'),
      DiffKind.removed => ('−', _removedColor(scheme), 'Removed'),
      _ => ('~', methodColor('POST', scheme.brightness), 'Changed'),
    };
    Widget value(String text, DiffKind kind) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: _tint(kind, scheme),
        borderRadius: BorderRadius.circular(4),
      ),
      child: SelectableText(text, style: small),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: what,
                child: SizedBox(
                  width: 16,
                  child: Text(
                    mark,
                    style: small.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      change.path,
                      key: Key('compare-change-$index'),
                      style: small.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (change.kind != DiffKind.added)
                          value(
                            change.left,
                            change.kind == DiffKind.changed
                                ? DiffKind.removed
                                : change.kind,
                          ),
                        if (change.kind == DiffKind.changed)
                          Icon(
                            Icons.arrow_forward,
                            size: 14,
                            color: scheme.outline,
                          ),
                        if (change.kind != DiffKind.removed)
                          value(
                            change.right,
                            change.kind == DiffKind.changed
                                ? DiffKind.added
                                : change.kind,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('compare-copy-path-$index'),
                tooltip: 'Copy the path, for a test or capture',
                iconSize: 15,
                visualDensity: VisualDensity.compact,
                color: scheme.outline,
                icon: const Icon(Icons.copy),
                onPressed: () => _copy(change.path),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A run of lines the same on both sides, folded away.
typedef _Fold = ({int start, int end});

/// The bodies line by line, with runs of unchanged lines folded away.
class _Lines extends StatefulWidget {
  const _Lines({required this.comparison});

  final Comparison comparison;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  /// Unchanged lines kept on either side of a change.
  static const _context = 3;

  /// Folds that were opened, by the line they start at.
  final _opened = <int>{};

  /// The rows to show: a line by its position, or a fold.
  List<Object> get _rows {
    final lines = widget.comparison.lines;
    final rows = <Object>[];
    var i = 0;
    while (i < lines.length) {
      if (lines[i].kind != DiffKind.same) {
        rows.add(i++);
        continue;
      }
      var end = i;
      while (end < lines.length && lines[end].kind == DiffKind.same) {
        end++;
      }
      // Keep a few lines next to a change, and fold the rest.
      final keepBefore = i == 0 ? 0 : _context;
      final keepAfter = end == lines.length ? 0 : _context;
      final foldStart = i + keepBefore;
      final foldEnd = end - keepAfter;
      if (foldEnd - foldStart > 1 && !_opened.contains(foldStart)) {
        for (var j = i; j < foldStart; j++) {
          rows.add(j);
        }
        rows.add((start: foldStart, end: foldEnd));
        for (var j = foldEnd; j < end; j++) {
          rows.add(j);
        }
      } else {
        for (var j = i; j < end; j++) {
          rows.add(j);
        }
      }
      i = end;
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = widget.comparison;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    if (c.lines.isEmpty) {
      return Center(
        child: Text(
          c.sameBody
              ? 'Both bodies are empty.'
              : 'Binary bodies are not shown.',
          style: muted,
        ),
      );
    }
    final rows = _rows;
    // Wide enough for the longest line number.
    final digits = '${c.lines.length}'.length;
    final gutter = 8.0 + digits * 8;
    final small = mono.copyWith(fontSize: 12);
    final faint = small.copyWith(color: scheme.outline);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.rough || c.json)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              [
                if (c.json) 'JSON is shown indented, with keys sorted.',
                if (c.rough)
                  'The bodies have little in common, so the differences in '
                      'the middle are shown as all removed, then all added.',
              ].join(' '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        Expanded(
          child: SelectionArea(
            child: ListView.builder(
              key: const Key('compare-lines'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              itemCount: rows.length,
              itemBuilder: (context, i) {
                final row = rows[i];
                if (row is _Fold) {
                  final count = row.end - row.start;
                  return InkWell(
                    key: Key('compare-fold-${row.start}'),
                    onTap: () => setState(() => _opened.add(row.start)),
                    child: Container(
                      color: scheme.surfaceContainerHigh,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 3,
                      ),
                      child: Text(
                        '⋯ $count unchanged ${count == 1 ? 'line' : 'lines'}',
                        style: faint,
                      ),
                    ),
                  );
                }
                final line = c.lines[row as int];
                final mark = switch (line.kind) {
                  DiffKind.added => '+',
                  DiffKind.removed => '−',
                  _ => ' ',
                };
                return Container(
                  color: _tint(line.kind, scheme),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: gutter,
                        child: Text(
                          line.left?.toString() ?? '',
                          textAlign: TextAlign.right,
                          style: faint,
                        ),
                      ),
                      SizedBox(
                        width: gutter,
                        child: Text(
                          line.right?.toString() ?? '',
                          textAlign: TextAlign.right,
                          style: faint,
                        ),
                      ),
                      SizedBox(
                        width: 20,
                        child: Text(
                          mark,
                          textAlign: TextAlign.center,
                          style: small.copyWith(
                            color: line.kind == DiffKind.added
                                ? _addedColor(scheme)
                                : _removedColor(scheme),
                          ),
                        ),
                      ),
                      Expanded(child: Text(line.text, style: small)),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// The headers of both responses, those that differ first.
class _Headers extends StatefulWidget {
  const _Headers({required this.comparison});

  final Comparison comparison;

  @override
  State<_Headers> createState() => _HeadersState();
}

class _HeadersState extends State<_Headers> {
  bool _all = false;
  bool _noisy = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final headers = widget.comparison.headers;
    bool noisy(HeaderDiff h) => _noisyHeaders.contains(h.name.toLowerCase());
    final differ = headers.where((h) => h.kind != DiffKind.same).toList();
    final hidden = _noisy ? 0 : differ.where(noisy).length;
    final shown = [
      for (final h in headers)
        if ((_all || h.kind != DiffKind.same) && (_noisy || !noisy(h))) h,
    ];
    final small = mono.copyWith(fontSize: 12);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Wrap(
          spacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Check(
              key: const Key('compare-headers-all'),
              value: _all,
              label: 'Show the headers that are the same',
              onChanged: (v) => setState(() => _all = v),
            ),
            _Check(
              key: const Key('compare-headers-noisy'),
              value: _noisy,
              label: hidden == 0
                  ? 'Show dates, request ids and the like'
                  : 'Show dates, request ids and the like ($hidden hidden)',
              onChanged: (v) => setState(() => _noisy = v),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'No header differs.',
              key: const Key('compare-no-header-changes'),
              style: muted,
            ),
          ),
        for (final h in shown)
          Container(
            key: Key('compare-header-${h.name.toLowerCase()}'),
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _tint(h.kind, scheme),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: SelectableText(
                    h.name,
                    style: small.copyWith(color: scheme.primary),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: SelectableText(
                    h.kind == DiffKind.same ? h.right : h.left,
                    style: small.copyWith(
                      decoration: h.kind == DiffKind.changed
                          ? TextDecoration.lineThrough
                          : null,
                      color: h.kind == DiffKind.same ? null : scheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: SelectableText(
                    h.kind == DiffKind.same ? '' : h.right,
                    style: small,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(4),
    onTap: () => onChanged(!value),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: value,
          visualDensity: VisualDensity.compact,
          onChanged: (v) => onChanged(v ?? false),
        ),
        Flexible(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        const SizedBox(width: 4),
      ],
    ),
  );
}
