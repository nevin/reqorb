import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:reqorb/bridge/engine.dart';
import 'package:reqorb/compare/compare_page.dart';
import 'package:reqorb/har/har_actions.dart';
import 'package:reqorb/response/response_view.dart';
import 'package:reqorb/shared/theme.dart';
import 'package:reqorb/src/rust/api/core.dart';
import 'package:reqorb/workspace/workspace_store.dart';

/// Shows every request sent before, newest first. Returns the one chosen
/// to open again, if one was. With [choosing], the page is for picking one
/// and says so in its title.
Future<HistoryEntry?> showHistory(
  BuildContext context,
  WorkspaceStore store, {
  String? choosing,
}) => Navigator.of(context).push(
  MaterialPageRoute<HistoryEntry>(
    fullscreenDialog: true,
    builder: (_) => HistoryPage(store: store, choosing: choosing),
  ),
);

/// An entry of the history as one side of a comparison.
CompareSide historySide(HistoryEntry entry, {DateTime? now}) {
  final sent = DateTime.fromMillisecondsSinceEpoch(entry.exchange.startedMs);
  final day = dayOf(sent, now ?? DateTime.now());
  return CompareSide(
    label: [
      if (entry.name.isNotEmpty) entry.name,
      day == 'Today' ? _clock(sent) : '$day ${_clock(sent)}',
    ].join(' · '),
    response: entry.exchange.response,
    method: entry.exchange.request.method,
    url: entry.exchange.request.url,
    cut: entry.cut,
  );
}

/// The heading a request sent at [time] is listed under.
String dayOf(DateTime time, DateTime now) {
  final day = DateTime(time.year, time.month, time.day);
  final today = DateTime(now.year, now.month, now.day);
  final ago = today.difference(day).inDays;
  if (ago <= 0) return 'Today';
  if (ago == 1) return 'Yesterday';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)}';
}

String _clock(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

/// What a search found in one entry of history: whether it matched, and,
/// when the words were found in what was sent or received rather than in
/// the address, a little of the text around the first of them.
typedef HistoryMatch = ({bool matches, String? snippet});

/// The text searched in each entry, lower-cased once and kept, as bodies
/// can be large and are searched again at every key.
final _addressText = Expando<String>();
final _contentText = Expando<String>();

String _address(HistoryEntry entry) => _addressText[entry] ??=
    '${entry.exchange.request.method} ${entry.exchange.request.url} '
            '${entry.exchange.response.status} ${entry.name}'
        .toLowerCase();

/// The headers and bodies, as they are shown, in one text.
String _content(HistoryEntry entry) {
  final request = entry.exchange.request;
  final response = entry.exchange.response;
  return [
    for (final h in request.headers) '${h.name}: ${h.value}',
    request.body ?? '',
    for (final h in response.headers) '${h.name}: ${h.value}',
    response.body,
  ].join('\n');
}

/// Whether [entry] has every one of [words], which are lower case: in its
/// address, method, status or name, and with [bodies], in its headers and
/// bodies too.
HistoryMatch matchHistory(
  HistoryEntry entry,
  List<String> words, {
  required bool bodies,
}) {
  final address = _address(entry);
  final outside = [
    for (final w in words)
      if (!address.contains(w)) w,
  ];
  if (outside.isEmpty) return (matches: true, snippet: null);
  if (!bodies) return (matches: false, snippet: null);
  final content = _contentText[entry] ??= _content(entry).toLowerCase();
  if (!outside.every(content.contains)) return (matches: false, snippet: null);
  // Shown from the text as it was, at the place found in its lower case,
  // which has the same length for all but a few scripts.
  final original = _content(entry);
  final at = content.indexOf(outside.first);
  final start = (at - 40).clamp(0, original.length);
  final end = (at + outside.first.length + 60).clamp(0, original.length);
  final around = original
      .substring(start, end)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return (
    matches: true,
    snippet:
        '${start > 0 ? '…' : ''}$around${end < original.length ? '…' : ''}',
  );
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, required this.store, this.choosing});

  final WorkspaceStore store;

  /// What the entry is being chosen for, as the title says, when the page
  /// is for picking one rather than for opening it.
  final String? choosing;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  final _search = TextEditingController();

  /// Whether the search looks into headers and bodies as well.
  bool _bodies = false;

  /// Waits for typing to pause before searching bodies again.
  Timer? _typing;

  /// The entry waiting for another to be compared with, if any.
  HistoryEntry? _comparing;

  WorkspaceStore get _store => widget.store;

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// The entries matching every word typed, newest first.
  List<(HistoryEntry, String?)> _matching() {
    final words = _search.text.toLowerCase().split(' ')
      ..removeWhere((w) => w.isEmpty);
    return [
      for (final entry in _store.history.reversed)
        if (matchHistory(entry, words, bodies: _bodies) case (
          matches: true,
          :final snippet,
        ))
          (entry, snippet),
    ];
  }

  void _searchChanged() {
    _typing?.cancel();
    if (!_bodies) return setState(() {});
    _typing = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() {});
    });
  }

  Future<void> _clear() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear history?'),
        content: Text(
          'This forgets all ${_store.history.length} requests and their '
          'responses. Saved requests are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('history-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (sure == true) _store.clearHistory();
  }

  /// The send of the same request just before [entry], if there was one.
  HistoryEntry? _before(HistoryEntry entry) {
    final request = entry.exchange.request;
    HistoryEntry? found;
    for (final other in _store.history) {
      final sent = other.exchange;
      if (identical(other, entry) ||
          sent.startedMs > entry.exchange.startedMs ||
          sent.request.method != request.method ||
          sent.request.url != request.url) {
        continue;
      }
      if (found == null || sent.startedMs >= found.exchange.startedMs) {
        found = other;
      }
    }
    return found;
  }

  /// Compares two entries, the earlier on the left.
  void _compareEntries(HistoryEntry a, HistoryEntry b) {
    final (left, right) = a.exchange.startedMs <= b.exchange.startedMs
        ? (a, b)
        : (b, a);
    setState(() => _comparing = null);
    showComparison(
      context,
      historySide(left),
      historySide(right),
      _store.settings.indent,
    );
  }

  Future<void> _menu(HistoryEntry entry, Offset at) async {
    final before = _before(entry);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final chosen = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromRect(
        at & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          key: const Key('history-open'),
          value: () => Navigator.of(context).pop(entry),
          child: const Text('Open'),
        ),
        PopupMenuItem(
          key: const Key('history-compare-before'),
          enabled: before != null,
          value: before == null ? null : () => _compareEntries(before, entry),
          child: const Text('Compare with the send before'),
        ),
        PopupMenuItem(
          key: const Key('history-compare-with'),
          value: () => setState(() => _comparing = entry),
          child: const Text('Compare with…'),
        ),
      ],
    );
    chosen?.call();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final entries = _matching();
        final now = DateTime.now();
        final unreadable = _store.unreadableHistory;
        // A heading goes above the first request of each day.
        final rows = <Widget>[];
        String? heading;
        for (final (index, (entry, snippet)) in entries.indexed) {
          final sent = DateTime.fromMillisecondsSinceEpoch(
            entry.exchange.startedMs,
          );
          final day = dayOf(sent, now);
          if (day != heading) {
            heading = day;
            rows.add(
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text(
                  day,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          }
          rows.add(
            _HistoryRow(
              key: Key('history-row-$index'),
              entry: entry,
              sent: sent,
              snippet: snippet,
              chosen: identical(entry, _comparing),
              onOpen: () => switch (_comparing) {
                final first? when !identical(first, entry) => _compareEntries(
                  first,
                  entry,
                ),
                // A tap on the one waiting puts it back.
                _? => setState(() => _comparing = null),
                null => Navigator.of(context).pop(entry),
              },
              // Picking one for something else leaves no room for more.
              onMenu: widget.choosing == null ? (at) => _menu(entry, at) : null,
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(
              widget.choosing ??
                  (_store.history.isEmpty
                      ? 'History'
                      : 'History · ${_store.history.length}'),
            ),
            actions: [
              IconButton(
                key: const Key('history-analyze'),
                tooltip: 'Analyse history',
                icon: const Icon(Icons.insights),
                onPressed: _store.history.isEmpty
                    ? null
                    : () => showHarAnalysis(
                        context,
                        _store,
                        name: 'History',
                        text: Engine.of(context).exportHar(
                          exchanges: [
                            for (final e in _store.history) e.exchange,
                          ],
                        ),
                      ),
              ),
              IconButton(
                key: const Key('history-clear'),
                tooltip: 'Clear history',
                icon: const Icon(Icons.delete_outline),
                onPressed: _store.history.isEmpty && unreadable == 0
                    ? null
                    : _clear,
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('history-search'),
                        controller: _search,
                        autocorrect: false,
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search, size: 18),
                          hintText: _bodies
                              ? 'Search addresses, headers and bodies'
                              : 'Search by address, method, status or name',
                        ),
                        onChanged: (_) => _searchChanged(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      key: const Key('history-bodies'),
                      label: const Text('Bodies'),
                      tooltip: 'Search headers and bodies too',
                      selected: _bodies,
                      onSelected: (on) => setState(() => _bodies = on),
                    ),
                  ],
                ),
              ),
              if (_comparing case final first?)
                Container(
                  key: const Key('history-comparing'),
                  margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.difference_outlined,
                        size: 18,
                        color: scheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Choose the response to compare with '
                          '${historySide(first).label}',
                          style: TextStyle(color: scheme.onSecondaryContainer),
                        ),
                      ),
                      TextButton(
                        key: const Key('history-compare-cancel'),
                        onPressed: () => setState(() => _comparing = null),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ),
              if (unreadable > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(
                    '$unreadable earlier '
                    '${unreadable == 1 ? 'request' : 'requests'} cannot be '
                    'shown: they were encrypted with a key that is not in '
                    'this keychain.',
                    key: const Key('history-unreadable'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              Expanded(
                child: entries.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _store.history.isEmpty
                                ? _store.settings.historyLimit == 0
                                      ? 'History is switched off in Settings.'
                                      : 'Requests you send are listed here, '
                                            'with their responses.'
                                : 'No request matches',
                            key: const Key('history-empty'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      )
                    : ListView(children: rows),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    super.key,
    required this.entry,
    required this.sent,
    required this.onOpen,
    this.snippet,
    this.chosen = false,
    this.onMenu,
  });

  final HistoryEntry entry;
  final DateTime sent;
  final VoidCallback onOpen;

  /// Whether this is the entry waiting to be compared with another.
  final bool chosen;

  /// Shows what can be done with the entry, at a point on the screen.
  final ValueChanged<Offset>? onMenu;

  /// Where a search matched, when it was in a header or body.
  final String? snippet;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final request = entry.exchange.request;
    final response = entry.exchange.response;
    final small = mono.copyWith(fontSize: 12);
    final muted = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    final uri = Uri.tryParse(request.url);
    final path = uri == null || uri.host.isEmpty
        ? request.url
        : '${uri.path.isEmpty ? '/' : uri.path}'
              '${uri.hasQuery ? '?${uri.query}' : ''}';
    final menu = onMenu;
    return GestureDetector(
      onSecondaryTapUp: menu == null
          ? null
          : (details) => menu(details.globalPosition),
      child: InkWell(
        onTap: onOpen,
        onLongPress: menu == null
            ? null
            : () {
                final box = context.findRenderObject() as RenderBox?;
                menu(box?.localToGlobal(const Offset(48, 24)) ?? Offset.zero);
              },
        child: Container(
          color: chosen ? scheme.secondaryContainer : null,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(
                  '${response.status}',
                  style: small.copyWith(
                    color: statusColor(response.status, scheme),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              SizedBox(
                width: 58,
                child: Text(
                  request.method,
                  overflow: TextOverflow.ellipsis,
                  style: small.copyWith(
                    color: methodColor(request.method, scheme.brightness),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name.isEmpty ? path : entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: entry.name.isEmpty ? small : null,
                    ),
                    Text(
                      [
                        if (entry.name.isNotEmpty) path,
                        if (uri != null && uri.host.isNotEmpty) uri.host,
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                    if (snippet case final snippet?)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          snippet,
                          key: const Key('history-snippet'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: small.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${response.elapsedMs} ms  ·  '
                '${formatSize(response.sizeBytes)}  ·  ${_clock(sent)}',
                style: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
