/// The main page: the request being edited, its response and the sidebar.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide FormField;
import 'package:flutter/services.dart';
import 'package:reqorb/editor/code_controller.dart';
import 'package:reqorb/graphql/graphql_editor.dart';
import 'package:reqorb/graphql/graphql_session.dart';
import 'package:reqorb/graphql/schema_browser.dart';
import 'package:reqorb/compare/compare_page.dart';
import 'package:reqorb/har/har_actions.dart';
import 'package:reqorb/history/history_page.dart';
import 'package:reqorb/palette/command_palette.dart';
import 'package:reqorb/protocols/grpc_session.dart';
import 'package:reqorb/protocols/ws_session.dart';
import 'package:reqorb/request/environment_picker.dart';
import 'package:reqorb/request/request_tab.dart';
import 'package:reqorb/request/request_title.dart';
import 'package:reqorb/request/collection_review.dart';
import 'package:reqorb/request/tab_strip.dart';
import 'package:reqorb/request/url_bar.dart';
import 'package:reqorb/request/send_session.dart';
import 'package:reqorb/environments/environments.dart';
import 'package:reqorb/files/file_page.dart';
import 'package:reqorb/protocols/grpc_view.dart';
import 'package:reqorb/protocols/ws_view.dart';
import 'package:reqorb/request/auth_editor.dart';
import 'package:reqorb/request/body_editor.dart';
import 'package:reqorb/request/code_dialog.dart';
import 'package:reqorb/request/cookies_tab.dart';
import 'package:reqorb/request/key_value_editor.dart';
import 'package:reqorb/request/request_draft.dart';
import 'package:reqorb/request/request_editor.dart';
import 'package:reqorb/request/request_settings_editor.dart';
import 'package:reqorb/request/save_dialog.dart';
import 'package:reqorb/request/scripts_editor.dart';
import 'package:reqorb/request/tests_editor.dart';
import 'package:reqorb/response/response_view.dart';
import 'package:reqorb/runner/collection_run.dart';
import 'package:reqorb/runner/runner_dialog.dart';
import 'package:reqorb/spec/spec_page.dart';
import 'package:reqorb/settings/settings_dialog.dart';
import 'package:reqorb/shared/app_menu.dart';
import 'package:reqorb/shared/messages.dart';
import 'package:reqorb/shared/shortcuts_dialog.dart';
import 'package:reqorb/shared/split_view.dart';
import 'package:reqorb/shared/theme.dart';
import 'package:reqorb/sidebar/sidebar.dart';
import 'package:reqorb/src/rust/api/core.dart';
import 'package:reqorb/transfer/export_actions.dart';
import 'package:reqorb/transfer/import_actions.dart';
import 'package:reqorb/workspace/collection_actions.dart';
import 'package:reqorb/workspace/workspace_store.dart';

/// How narrow and how wide the sidebar can be dragged.
const _sidebarNarrowest = 200, _sidebarWidest = 520;

class RequestPage extends StatefulWidget {
  const RequestPage({super.key, required this.store});

  final WorkspaceStore store;

  @override
  State<RequestPage> createState() => _RequestPageState();
}

class _RequestPageState extends State<RequestPage> {
  final _scaffold = GlobalKey<ScaffoldState>();

  /// The requests that are open, and which of them is showing. The names
  /// below are shorthand for the parts of the one showing.
  late final _tabs = [_newTab(url: 'https://httpbin.org/get')];
  int _active = 0;

  RequestTab get _tab => _tabs[_active];
  RequestDraft get _draft => _tab.draft;

  TextEditingController get _url => _draft.url;
  CodeController get _headers => _draft.headers;
  CodeController get _tests => _draft.tests;
  CodeController get _captures => _draft.captures;
  CodeController get _body => _draft.body;
  CodeController get _urlEncoded => _draft.urlEncoded;
  TextEditingController get _binary => _draft.binary;
  CodeController get _params => _draft.params;

  String get _method => _draft.method;
  set _method(String value) => _draft.method = value;
  BodyMode get _bodyMode => _draft.bodyMode;
  set _bodyMode(BodyMode value) => _draft.bodyMode = value;
  List<FormField> get _formData => _draft.formData;
  set _formData(List<FormField> value) => _draft.formData = value;
  Auth? get _auth => _draft.auth;
  set _auth(Auth? value) => _draft.auth = value;
  RequestSettings? get _settings => _draft.settings;
  set _settings(RequestSettings? value) => _draft.settings = value;
  String? get _grpcMethod => _draft.grpcMethod;
  set _grpcMethod(String? value) => _draft.grpcMethod = value;
  String? get _protoPath => _draft.protoPath;
  set _protoPath(String? value) => _draft.protoPath = value;
  int get _generation => _draft.generation;

  /// Key-value tabs currently in Bulk Edit mode.
  final _bulk = <String>{};

  /// The saved request being edited, if the editor was opened from one.
  RequestRef? get _origin => _tab.origin;
  set _origin(RequestRef? ref) {
    _tab.origin = ref;
    _tab.savedName = ref == null ? null : _store.itemAt(ref)?.name;
  }

  /// Whether the docked sidebar is hidden to give the editor more room.
  bool _sidebarCollapsed = false;

  /// How wide the sidebar is while its edge is being dragged; otherwise
  /// as wide as the settings say it was left.
  double? _sidebarDrag;

  double get _sidebarWidth =>
      _sidebarDrag ??
      _store.settings.sidebarWidth
          .clamp(_sidebarNarrowest, _sidebarWidest)
          .toDouble();

  /// Share of the space the request editor takes; the response has the rest.
  /// Where the divider is while it is being dragged; otherwise where the
  /// settings say it was left.
  double? _split;

  final _urlFocus = FocusNode();

  /// The name given to a request that has not been saved yet.
  String? get _draftName => _tab.draftName;
  set _draftName(String? name) => _tab.draftName = name;

  /// Notifies on any edit to the request, for the title and the tab badges.
  Listenable get _edits => _draft;

  void _touch() => _draft.touch();

  WorkspaceStore get _store => widget.store;

  // The three kinds of request each have a session that does the talking
  // and holds what came back; the names below are shorthand for their state.
  SendSession get _http => _tab.http;
  WsSession get _ws => _tab.ws;
  GrpcSession get _grpc => _tab.grpc;
  late final _graphql = GraphqlSession(_store.engine, _store);

  bool get _sending => _http.sending;
  Sent? get _sent => _http.sent;
  String? get _error => _http.error;
  bool get _wsOpen => _ws.open;
  bool get _wsConnecting => _ws.connecting;
  List<WsEntry> get _wsLog => _ws.log;
  GrpcSchema? get _grpcSchema => _grpc.schema;
  bool get _grpcBusy => _grpc.busy;
  GrpcReply? get _grpcReply => _grpc.reply;
  String? get _grpcError => _grpc.error;

  List<Variable> get _variables => _store.variablesFor(_origin?.collection);

  /// What can be written between `{{` and `}}` in the open request.
  List<String> get _variableNames => [
    for (final variable in _variables)
      if (variable.enabled) variable.key,
  ];

  void _sessionChanged() => setState(() {});

  /// The requests of tabs that were closed, the latest last, to open again.
  final _closed = <({Request request, RequestRef? origin, String? name})>[];

  /// Carries what is chosen in the menu bar, where the platform has one.
  static const _menu = MethodChannel('reqorb/menu');

  /// Whether the sidebar is beside the editor rather than in a drawer.
  bool _docked = true;

  @override
  void initState() {
    super.initState();
    _graphql.addListener(_sessionChanged);
    _menu.setMethodCallHandler((call) async {
      // The menu bar stays live over a dialog or another page, but what
      // it does belongs to this one.
      if (call.method != 'run' || !mounted) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      _commands[call.arguments]?.call();
    });
    _lifecycle = AppLifecycleListener(onResume: _store.checkFolders);
  }

  /// Coming back to the app, as after a pull in a terminal, takes up what
  /// changed in the folders that collections are kept in.
  late final AppLifecycleListener _lifecycle;

  @override
  void dispose() {
    _menu.setMethodCallHandler(null);
    _lifecycle.dispose();
    for (final tab in _tabs) {
      tab.sessions.removeListener(_sessionChanged);
      tab.dispose();
    }
    _graphql.dispose();
    _urlFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ tabs

  /// Makes a tab whose conversations redraw the page as they move on.
  RequestTab _newTab({String url = ''}) =>
      RequestTab(_store.engine, _store, url: url)
        ..sessions.addListener(_sessionChanged);

  /// Brings a tab forward for something to be opened in: the one showing
  /// if nothing has been done in it, otherwise a new one.
  void _useFreshTab() {
    if (_tab.blank) return;
    _tabs.add(_newTab());
    _active = _tabs.length - 1;
  }

  /// Moves to the tab [step] places along, wrapping round at either end.
  void _stepTab(int step) => _selectTab((_active + step) % _tabs.length);

  /// Moves to the tab at [index], if there is one.
  void _selectPlace(int index) {
    if (index < _tabs.length) _selectTab(index);
  }

  /// Stops whatever the open request is waiting on, as its button would.
  void _stopRunning() {
    if (_isGrpc && _grpc.calling) {
      _grpc.stop();
    } else if (!_isGrpc && !_isWs && _sending) {
      _cancel();
    }
  }

  void _selectTab(int index) {
    if (index == _active) return;
    setState(() {
      _active = index;
      _graphql.reset();
    });
  }

  /// Closes a tab, after making sure unsaved edits to a saved request are
  /// not lost without being asked. The last tab makes way for a new one.
  /// Returns whether it was closed, rather than kept after all.
  Future<bool> _closeTab(int index) async {
    final tab = _tabs[index];
    final origin = tab.origin;
    if (tab.dirty && origin != null && _store.settings.confirmDiscard) {
      final name = _store.itemAt(origin)?.name ?? tab.savedName;
      final save = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save changes?'),
          content: Text(
            '"$name" has changes that have not been saved. '
            'Discarding them cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const Key('discard-changes'),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Discard'),
            ),
            FilledButton(
              key: const Key('save-changes'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (save == null || !mounted) return false;
      if (save) _store.updateRequest(origin, tab.draft.toRequest());
    }
    // The dialog took a moment; the tab may have moved meanwhile.
    final at = _tabs.indexOf(tab);
    if (at < 0) return false;
    if (!tab.blank) {
      _closed.add((
        request: tab.draft.toRequest(),
        origin: tab.origin,
        name: tab.origin == null ? tab.draftName : tab.savedName,
      ));
      if (_closed.length > 20) _closed.removeAt(0);
    }
    setState(() {
      _tabs.removeAt(at);
      if (_tabs.isEmpty) _tabs.add(_newTab());
      if (_active > at || _active >= _tabs.length) _active--;
      if (_active < 0) _active = 0;
      _graphql.reset();
    });
    tab.sessions.removeListener(_sessionChanged);
    // An open socket is closed with its tab.
    tab.ws.reset();
    // Let go of the tab once the widgets showing it have gone.
    WidgetsBinding.instance.addPostFrameCallback((_) => tab.dispose());
    return true;
  }

  /// Puts the tab at [from] where the one at [to] is, the rest making
  /// room; the tab showing stays the one showing.
  void _moveTab(int from, int to) {
    if (from == to || from >= _tabs.length || to >= _tabs.length) return;
    setState(() {
      final showing = _tab;
      _tabs.insert(to, _tabs.removeAt(from));
      _active = _tabs.indexOf(showing);
    });
  }

  /// Moves a saved request elsewhere in the sidebar. The tabs open on
  /// saved requests follow them to where they are afterwards.
  void _moveItem(RequestRef from, RequestRef to) {
    final open = {
      for (final tab in _tabs)
        if (tab.origin case final origin?) tab: _store.itemAt(origin),
    };
    if (!_store.moveItem(from, to)) return;
    setState(() {
      for (final MapEntry(key: tab, value: item) in open.entries) {
        if (item == null) continue;
        if (_store.refOf(item) case final now?) tab.origin = now;
      }
    });
  }

  /// Closes [tabs] one after another, stopping at one that is kept.
  Future<void> _closeTabs(List<RequestTab> tabs) async {
    for (final tab in tabs) {
      final at = _tabs.indexOf(tab);
      if (at >= 0 && !await _closeTab(at)) return;
    }
  }

  /// Opens the tab closed last again: a saved request as it is saved now,
  /// and one that was never saved as it was left.
  void _reopenTab() {
    if (_closed.isEmpty) return;
    final closed = _closed.removeLast();
    final origin = closed.origin;
    final item = origin == null ? null : _store.itemAt(origin);
    if (origin != null && item?.request != null && item?.name == closed.name) {
      _open(origin);
    } else {
      _openUnsaved(closed.name, closed.request);
    }
  }

  /// Opens a copy of the tab at [index], as a request not saved anywhere.
  void _duplicateTab(int index) => _openUnsaved(
    '${_tabLabels()[index].name} copy',
    _tabs[index].draft.toRequest(),
  );

  /// Shows [request] in a tab of its own, as one that is not saved yet.
  void _openUnsaved(String? name, Request request) {
    setState(() {
      _useFreshTab();
      _wsReset();
      _grpcReset();
      _draft.load(request);
      _draft.saved = null;
      _origin = null;
      _http.reset();
      _graphql.reset();
      _draftName = name;
    });
  }

  /// Fills the request in from a curl command pasted where its address
  /// goes, as copied from a browser's network tab or from documentation.
  Future<void> _pasteCurl(String text) async {
    final tab = _tab;
    // The field is one line, so the line breaks of a command written over
    // several have gone, leaving the backslashes that continued them.
    final command = text.replaceAll(RegExp(r'''\\\s+(?=[-'"]|https?:)'''), ' ');
    Request? firstOf(List<Item> items) {
      for (final item in items) {
        if (item.request ?? firstOf(item.items) case final request?) {
          return request;
        }
      }
      return null;
    }

    Request? request;
    try {
      final result = await _store.engine.importText(
        text: command,
        nameHint: 'Pasted',
      );
      request = result.collections
          .map((collection) => firstOf(collection.items))
          .nonNulls
          .firstOrNull;
    } catch (_) {
      // Left as it was pasted, to be put right by hand.
    }
    if (!mounted || _tab != tab) return;
    if (request == null) {
      showMessage(context, 'That curl command could not be read.');
      return;
    }
    final filled = request;
    setState(() {
      // A saved request stays the one it was, now with edits to save.
      final saved = _draft.saved;
      _wsReset();
      _grpcReset();
      _draft.load(filled);
      _draft.saved = saved;
      _http.reset();
      _graphql.reset();
    });
    showMessage(context, 'Filled in from the curl command.');
  }

  /// Keeps the sidebar [width] wide, for this launch and the next.
  void _keepSidebarWidth(int width) {
    setState(() => _sidebarDrag = null);
    _store.updateSettings(_store.settings.copyWith(sidebarWidth: width));
  }

  /// Makes code larger or smaller by [step] points; back to the usual
  /// size with none.
  void _zoom(int step) => _store.updateSettings(
    _store.settings.copyWith(
      fontSize: step == 0 ? 13 : (_store.settings.fontSize + step).clamp(9, 28),
    ),
  );

  /// What the menu bar and the shortcuts can ask for, by name.
  Map<String, VoidCallback> get _commands => {
    'newRequest': _newRequest,
    'newCollection': () => newCollection(context, _store),
    'openFile': () => openFile(context),
    'openFolder': () => openCollectionFolder(context, _store),
    'importFile': () => importFromFile(context, _store),
    'importUrl': () => importFromUrl(context, _store),
    'importPaste': () => importFromPaste(context, _store),
    'save': _save,
    'duplicateTab': () => _duplicateTab(_active),
    'closeTab': () => _closeTab(_active),
    'reopenTab': _reopenTab,
    'nextTab': () => _stepTab(1),
    'previousTab': () => _stepTab(-1),
    'send': _primary,
    'stop': _stopRunning,
    'code': () {
      if (!_isWs && !_isGrpc) _showCode();
    },
    'compare': _compare,
    'focusUrl': _urlFocus.requestFocus,
    'sidebar': () => _toggleSidebar(docked: _docked),
    'palette': () => _openPalette(() => _toggleSidebar(docked: _docked)),
    'zoomIn': () => _zoom(1),
    'zoomOut': () => _zoom(-1),
    'zoomReset': () => _zoom(0),
    'history': _openHistory,
    'specs': _openSpecs,
    'har': () => analyzeHarFile(context, _store),
    'environments': _manageEnvironments,
    'settings': () => SettingsDialog.show(context, _store),
    'shortcuts': () => showShortcuts(context),
  };

  /// After saved requests were removed or put back, positions may have
  /// moved. A tab follows its request to where it is now; one whose
  /// request has gone carries on as an unsaved one.
  void _reconcileTabs() => setState(() {
    for (final tab in _tabs) {
      final origin = tab.origin;
      if (origin == null) continue;
      final was = tab.draft.saved;
      bool isAt(RequestRef ref) {
        final item = _store.itemAt(ref);
        return item?.request != null &&
            item!.name == tab.savedName &&
            item.request!.method.toUpperCase() == was?.method &&
            item.request!.url == was?.url;
      }

      if (isAt(origin)) continue;
      // One removal or one return moves what follows it by one place, at
      // whichever level it happened.
      final moved = [
        for (final by in const [-1, 1]) ...[
          if (origin.collection != RequestRef.noCollection)
            RequestRef(origin.collection + by, origin.path),
          for (var level = 0; level < origin.path.length; level++)
            RequestRef(origin.collection, [
              for (final (i, index) in origin.path.indexed)
                i == level ? index + by : index,
            ]),
        ],
      ].where((ref) => !ref.path.contains(-1) && isAt(ref)).firstOrNull;
      if (moved != null) {
        tab.origin = moved;
      } else {
        tab.origin = null;
        tab.draftName = tab.savedName;
        tab.savedName = null;
        tab.draft.saved = null;
      }
    }
  });

  /// What the strip shows for each open request.
  List<OpenTab> _tabLabels() => [
    for (final tab in _tabs)
      (
        method: tab.draft.method,
        name:
            (tab.origin == null ? null : _store.itemAt(tab.origin!)?.name) ??
            tab.draftName ??
            tab.fallbackLabel,
        dirty: tab.dirty,
      ),
  ];

  List<Header> _parseHeaders() => _draft.parseHeaders();

  /// Whether the editor holds a WebSocket rather than an HTTP request.
  bool get _isWs => _method == 'WS';

  // ------------------------------------------------------------ websocket

  void _wsConnect() {
    final request = _request();
    if (request.url.isEmpty) {
      _urlFocus.requestFocus();
      showMessage(context, 'Enter an address to connect to');
      return;
    }
    _ws.connect(request, _variables);
  }

  void _wsDisconnect() => _ws.disconnect();

  void _wsSend() => _ws.send(_body.text);

  void _wsReset() => _ws.reset();

  /// Opens the conversation so far in the HAR analyser.
  void _wsAnalyse() {
    final har = _ws.har(redact: false);
    if (har == null) return;
    showHarAnalysis(context, _store, name: 'WebSocket log', text: har);
  }

  // ----------------------------------------------------------------- grpc

  bool get _isGrpc => _method == 'GRPC';

  /// Forgets the server's methods and the method chosen from them.
  void _grpcReset() {
    _grpc.reset();
    _grpcMethod = null;
    _protoPath = null;
  }

  /// Chooses a method, offering its blank message unless one is being written.
  void _grpcSelect(String path) {
    final methods = _grpcSchema?.methods ?? const <GrpcMethod>[];
    final examples = {for (final m in methods) m.example.trim()};
    setState(() {
      _grpcMethod = path;
      final text = _body.text.trim();
      if (text.isEmpty || text == '{}' || examples.contains(text)) {
        _body.text =
            methods.where((m) => m.path == path).firstOrNull?.example ?? '';
      }
    });
    _touch();
  }

  /// Loads the methods from [proto], or from the server when it is null.
  /// Returns whether they are now available.
  Future<bool> _grpcLoad({String? proto}) async {
    final request = _request();
    if (proto == null && request.url.isEmpty) {
      _urlFocus.requestFocus();
      showMessage(context, 'Enter the server address first');
      return false;
    }
    final schema = await _grpc.load(
      proto: proto,
      request: request,
      variables: _variables,
    );
    if (schema == null || !mounted) return false;
    setState(() => _protoPath = proto);
    final known = schema.methods.any((m) => m.path == _grpcMethod);
    if (!known && schema.methods.isNotEmpty) {
      _grpcSelect(schema.methods.first.path);
    }
    return true;
  }

  Future<void> _grpcChooseProto() async {
    final path = await pickFilePath();
    if (path != null && mounted) await _grpcLoad(proto: path);
  }

  Future<void> _grpcInvoke() async {
    if (_grpcBusy) return;
    // Loading the methods first saves a step the first time round.
    if (_grpcSchema == null && !await _grpcLoad(proto: _protoPath)) return;
    final method = _grpcMethod;
    if (_grpcSchema == null || !mounted) return;
    if (method == null) {
      showMessage(context, 'Choose a method to call');
      return;
    }
    await _grpc.call(
      request: _request(),
      method: method,
      messages: grpcMessages(_body.text),
      variables: _variables,
    );
  }

  // -------------------------------------------------------------- graphql

  /// Shows the body type chosen. GraphQL is sent with POST unless the
  /// method says otherwise, so a request still on GET is moved to it.
  void _setBodyMode(BodyMode mode) => setState(() {
    if (mode == BodyMode.graphQl &&
        _method == 'GET' &&
        _draft.graphqlQuery.text.isEmpty) {
      _method = 'POST';
    }
    _bodyMode = mode;
    _touch();
  });

  /// Asks the server for its schema. Returns it, or null if it would not
  /// say; the editor then shows why.
  Future<GraphQlSchema?> _graphqlFetch() async {
    final request = _request();
    if (request.url.isEmpty) {
      _urlFocus.requestFocus();
      showMessage(context, 'Enter the server address first');
      return null;
    }
    return _graphql.fetch(request, _variables);
  }

  /// Shows the server's schema, fetching it the first time, and writes a
  /// query for the field picked from it.
  Future<void> _graphqlBrowse() async {
    final schema = _graphql.schemaFor(_url.text) ?? await _graphqlFetch();
    if (schema == null || !mounted) return;
    final picked = await showSchemaBrowser(context, schema);
    if (picked == null || !mounted) return;
    final draft = _store.engine.graphqlDraft(
      schema: schema,
      kind: picked.kind,
      field: picked.field,
    );
    if (draft == null) return;
    final had = _draft.graphqlQuery.text.trim().isNotEmpty;
    final undo = _draft.useGraphqlDraft(draft);
    setState(() {});
    // Only a query that was written is worth offering back.
    if (had) showUndo(context, 'Query replaced', () => setState(undo));
  }

  /// What the main button and its shortcut do for the kind of request open.
  void _primary() {
    if (_isGrpc) {
      _grpcInvoke();
    } else if (!_isWs) {
      _send();
    } else if (_wsOpen) {
      _wsSend();
    } else if (!_wsConnecting) {
      _wsConnect();
    }
  }

  /// The request as typed, before variables are substituted.
  Request _request() => _draft.toRequest();

  String? _rawLanguage() => _draft.rawLanguage();

  void _setRawLanguage(String name) =>
      setState(() => _draft.setRawLanguage(name));

  /// Whether the open request differs from its saved copy.
  bool get _dirty => _origin != null && _draft.dirty;

  /// The open request's name: its saved one, or the one typed for a draft.
  String? get _name {
    final origin = _origin;
    return (origin == null ? null : _store.itemAt(origin)?.name) ?? _draftName;
  }

  /// Renames the saved request, or names the draft for when it is saved.
  void _rename(String name) {
    final origin = _origin;
    setState(() {
      if (origin != null && _store.itemAt(origin) != null) {
        _store.renameItem(origin, name);
        _tab.savedName = name;
      } else {
        _draftName = name;
      }
    });
  }

  /// The collection the open request is saved in, if any.
  String? get _collectionName {
    final origin = _origin;
    if (origin == null || _store.itemAt(origin) == null) return null;
    final inCollection =
        origin.collection >= 0 && origin.collection < _store.collections.length;
    return inCollection ? _store.collections[origin.collection].name : null;
  }

  void _setMethod(String method) => setState(() {
    // Leaving a WebSocket or gRPC request for another kind ends its session.
    if (_isWs && method != _method) _wsReset();
    if (_isGrpc && method != _method) _grpcReset();
    _method = method;
  });

  /// Shows a saved request: in the tab it is already open in, or else in
  /// a tab of its own.
  void _open(RequestRef ref) {
    final request = _store.itemAt(ref)?.request;
    if (request == null) return;
    final open = _tabs.indexWhere((tab) => tab.origin == ref);
    setState(() {
      if (open >= 0) {
        // Reloading it would throw away whatever has been typed since.
        _active = open;
        _graphql.reset();
        return;
      }
      _useFreshTab();
      _wsReset();
      _grpcReset();
      _draft.load(request);
      _origin = ref;
      _http.reset();
      _graphql.reset();
      _draftName = null;
    });
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
    }
  }

  /// Opens a tab for a request that is not saved anywhere yet.
  void _newRequest() {
    setState(() {
      _useFreshTab();
      _wsReset();
      _grpcReset();
      _origin = null;
      _draft.clear();
      _http.reset();
      _graphql.reset();
      _draftName = null;
    });
    _urlFocus.requestFocus();
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
    }
  }

  // -------------------------------------------------------------- palette

  /// Everything the palette offers: open tabs, saved requests,
  /// environments, then the actions of the app.
  List<PaletteItem> _paletteItems(VoidCallback toggleSidebar) {
    final items = <PaletteItem>[];
    final labels = _tabLabels();
    for (final (i, tab) in labels.indexed) {
      if (i == _active) continue;
      items.add(
        PaletteItem(
          title: tab.name,
          detail: tab.dirty ? 'unsaved changes' : '',
          kind: 'Open tab',
          method: tab.method,
          run: () => _selectTab(i),
        ),
      );
    }
    void walk(int collection, List<Item> list, List<int> parent, String where) {
      for (final (i, item) in list.indexed) {
        final ref = RequestRef(collection, [...parent, i]);
        if (item.request case final request?) {
          items.add(
            PaletteItem(
              title: item.name,
              detail: where,
              kind: 'Request',
              method: request.method,
              run: () => _open(ref),
            ),
          );
        }
        walk(
          collection,
          item.items,
          ref.path,
          where.isEmpty ? item.name : '$where / ${item.name}',
        );
      }
    }

    for (final (i, collection) in _store.collections.indexed) {
      walk(i, collection.items, const [], collection.name);
    }
    walk(RequestRef.noCollection, _store.requests, const [], '');

    final active = _store.activeEnvironment;
    for (final environment in _store.environments) {
      if (environment.name == active) continue;
      items.add(
        PaletteItem(
          title: 'Use ${environment.name}',
          kind: 'Environment',
          icon: Icons.layers_outlined,
          run: () => _store.setActiveEnvironment(environment.name),
        ),
      );
    }
    if (active != null) {
      items.add(
        PaletteItem(
          title: 'Use no environment',
          kind: 'Environment',
          icon: Icons.layers_clear_outlined,
          run: () => _store.setActiveEnvironment(null),
        ),
      );
    }

    PaletteItem action(
      String title,
      IconData icon,
      VoidCallback run, {
      String? shortcut,
      String detail = '',
    }) => PaletteItem(
      title: title,
      detail: detail,
      kind: 'Action',
      icon: icon,
      shortcut: shortcut,
      run: run,
    );
    final http = !_isWs && !_isGrpc;
    items.addAll([
      action(
        _isGrpc
            ? 'Call the method'
            : !_isWs
            ? 'Send the request'
            : _wsOpen
            ? 'Send the message'
            : 'Connect',
        Icons.send_outlined,
        _primary,
        shortcut: shortcutModifier == '⌘' ? '↵' : 'Enter',
      ),
      if ((_isGrpc && _grpc.calling) || (!_isGrpc && !_isWs && _sending))
        action('Stop', Icons.stop_circle_outlined, _stopRunning, shortcut: '.'),
      action('New request', Icons.add, _newRequest, shortcut: 'N'),
      action('Save the request', Icons.save_outlined, _save, shortcut: 'S'),
      if (http) action('Show as code', Icons.code, _showCode, detail: 'curl'),
      if (http && _sent != null && !_sending)
        action(
          'Compare the response with another',
          Icons.difference_outlined,
          _compare,
        ),
      action(
        'Close this tab',
        Icons.close,
        () => _closeTab(_active),
        shortcut: 'W',
      ),
      action('Duplicate this tab', Icons.copy_all_outlined, () {
        _duplicateTab(_active);
      }),
      if (_closed.isNotEmpty)
        action(
          'Reopen the closed tab',
          Icons.restore_page_outlined,
          _reopenTab,
          shortcut: '⇧T',
        ),
      action(
        'Go to the address',
        Icons.link,
        _urlFocus.requestFocus,
        shortcut: 'L',
      ),
      action(
        'Show or hide the sidebar',
        Icons.menu_open,
        toggleSidebar,
        shortcut: 'B',
      ),
      action('History', Icons.history, _openHistory),
      action(
        'Settings',
        Icons.settings_outlined,
        () => SettingsDialog.show(context, _store),
      ),
      action('Manage environments', Icons.tune, _manageEnvironments),
      action(
        'Keyboard shortcuts',
        Icons.keyboard_outlined,
        () => showShortcuts(context),
        shortcut: '/',
      ),
      action('Make code larger', Icons.zoom_in, () => _zoom(1), shortcut: '+'),
      action(
        'Make code smaller',
        Icons.zoom_out,
        () => _zoom(-1),
        shortcut: '-',
      ),
      action(
        'New collection',
        Icons.create_new_folder_outlined,
        () => newCollection(context, _store),
      ),
      for (final (i, collection) in _store.collections.indexed)
        if (collection.items.isNotEmpty)
          action(
            'Run ${collection.name}',
            Icons.play_arrow_outlined,
            () => showRunner(
              context,
              store: _store,
              name: collection.name,
              steps: runSteps(collection.items, i),
            ),
            detail: 'collection',
          ),
      action(
        'Import a file',
        Icons.file_download_outlined,
        () => importFromFile(context, _store),
        detail: 'Postman, OpenAPI, HAR',
      ),
      action(
        'Import from a URL',
        Icons.link,
        () => importFromUrl(context, _store),
        detail: 'swagger.json',
      ),
      action(
        'Paste to import',
        Icons.content_paste,
        () => importFromPaste(context, _store),
        detail: 'curl, JSON',
      ),
      action(
        'Open an API spec',
        Icons.description_outlined,
        _openSpecs,
        detail: 'OpenAPI, Swagger',
      ),
      action(
        'Open a file',
        Icons.file_open_outlined,
        () => openFile(context),
        detail: 'view and edit, any size',
      ),
      action(
        'Analyse a HAR file',
        Icons.insights,
        () => analyzeHarFile(context, _store),
        detail: 'timings, sizes, errors',
      ),
      if (_store.session.isNotEmpty) ...[
        action(
          'Analyse the session',
          Icons.timeline,
          () => analyzeSession(context, _store),
        ),
        action('Clear the session', Icons.clear_all, _store.clearSession),
      ],
    ]);
    return items;
  }

  void _openPalette(VoidCallback toggleSidebar) =>
      showCommandPalette(context, _paletteItems(toggleSidebar));

  // ---------------------------------------------------------------- specs

  /// Opens the spec page, which can hand back operations to try.
  void _openSpecs() {
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
    }
    showSpecs(context, _store, onTry: _tryOperation);
  }

  /// Opens an operation from a spec in a new, unsaved tab, behind the spec
  /// page, which stays open for more.
  void _tryOperation(String name, Request request) =>
      _openUnsaved(name, request);

  // -------------------------------------------------------------- compare

  /// One side of a comparison: [sent], under [label].
  CompareSide _sideOf(String label, Sent sent) => CompareSide(
    label: label,
    response: sent.response,
    method: sent.exchanges.lastOrNull?.request.method,
    url: sent.exchanges.lastOrNull?.request.url,
  );

  /// Compares this tab's response with another: the one before it in this
  /// tab, one in another tab, or one from the history.
  Future<void> _compare() async {
    final current = _sent;
    if (_isWs || _isGrpc || current == null || _sending) {
      showMessage(context, 'Send the request, then compare its response');
      return;
    }
    final names = _tabLabels();
    final previous = _http.previous;
    final others = [
      for (final (i, tab) in _tabs.indexed)
        if (i != _active && !tab.http.sending)
          if (tab.http.sent case final sent?) _sideOf(names[i].name, sent),
    ];
    String facts(CompareSide side) {
      final r = side.response;
      return [
        '${r.status} ${r.statusText}'.trim(),
        '${r.elapsedMs} ms',
        formatSize(r.sizeBytes.toInt()),
      ].join('  ·  ');
    }

    Widget option(Key key, String title, String? detail, Object value) =>
        SimpleDialogOption(
          key: key,
          onPressed: () => Navigator.pop(context, value),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              if (detail != null)
                Text(
                  detail,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        );

    const fromHistory = #history;
    final previousSide = previous == null
        ? null
        : _sideOf('Previous response', previous);
    final picked = await showDialog<Object>(
      context: context,
      builder: (context) => SimpleDialog(
        key: const Key('compare-choose'),
        title: const Text('Compare this response with…'),
        children: [
          if (previousSide != null)
            option(
              const Key('compare-previous'),
              'The previous response in this tab',
              facts(previousSide),
              previousSide,
            ),
          for (final (i, side) in others.indexed)
            option(
              Key('compare-tab-$i'),
              'The response in ${side.label}',
              facts(side),
              side,
            ),
          option(
            const Key('compare-history'),
            'A response from history…',
            null,
            fromHistory,
          ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final CompareSide other;
    if (picked case final CompareSide side) {
      other = side;
    } else {
      final entry = await showHistory(
        context,
        _store,
        choosing: 'Choose a response to compare with',
      );
      if (entry == null || !mounted) return;
      other = historySide(entry);
    }
    await showComparison(
      context,
      other,
      _sideOf('${names[_active].name} (now)', current),
      _store.settings.indent,
    );
  }

  // -------------------------------------------------------------- history

  /// Shows the requests sent before, and opens the one chosen.
  Future<void> _openHistory() async {
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
    }
    final entry = await showHistory(context, _store);
    if (entry == null || !mounted) return;
    await _showPast(entry);
  }

  /// Puts a request from the history in the editor as a new, unsaved one,
  /// with the response it got then.
  Future<void> _showPast(HistoryEntry entry) async {
    var request = entry.source;
    if (request == null) {
      // A redirect or an authorization round trip was never written by
      // hand, so it is read back from what was sent.
      final engine = _store.engine;
      try {
        final read = await engine.importHar(
          text: engine.exportHar(exchanges: [entry.exchange]),
          name: 'History',
          entries: [0],
        );
        request = read.collections.first.items.first.request;
      } catch (_) {
        // What was sent will do as it is.
      }
    }
    if (!mounted) return;
    setState(() {
      _useFreshTab();
      _wsReset();
      _grpcReset();
      _draft.load(request ?? entry.exchange.request);
      _draft.saved = null;
      _origin = null;
      _http.show(entry.exchange);
      _graphql.reset();
      _draftName = entry.name.isEmpty ? null : entry.name;
    });
    final sent = DateTime.fromMillisecondsSinceEpoch(entry.exchange.startedMs);
    showMessage(
      context,
      'From history: sent ${dayOf(sent, DateTime.now()).toLowerCase()} at '
      '${sent.hour.toString().padLeft(2, '0')}:'
      '${sent.minute.toString().padLeft(2, '0')}'
      '${entry.cut ? '. The body was too large to keep whole.' : ''}',
    );
  }

  Future<void> _send() async {
    final request = _request();
    if (_sending) return;
    if (request.url.isEmpty) {
      // Say why nothing happened, and put the cursor where the fix goes.
      _urlFocus.requestFocus();
      showMessage(context, 'Enter a URL to send the request');
      return;
    }
    var sending = request;
    final origin = _origin;
    if (needsReview(request) &&
        origin != null &&
        needsConsent(_store, origin.collection)) {
      switch (await askToReview(context, _store, origin.collection)) {
        case ReviewChoice.cancel:
          return;
        case ReviewChoice.skip:
          sending = withoutScripts(request);
        case ReviewChoice.allow:
          break;
      }
      if (!mounted) return;
    }
    await _http.send(sending, _variables, name: _name ?? '');
  }

  void _cancel() => _http.cancel();

  /// Shows the request as code in other languages.
  void _showCode() {
    final request = _request();
    if (request.url.isEmpty) {
      _urlFocus.requestFocus();
      showMessage(context, 'Enter a URL to write the request as code');
      return;
    }
    showCodeDialog(
      context,
      request: request,
      variables: _variables,
      name: _name ?? '',
    );
  }

  Future<void> _save() async {
    final request = _request();
    final origin = _origin;
    if (origin != null && _store.itemAt(origin)?.request != null) {
      _store.updateRequest(origin, request);
      setState(_draft.markSaved);
      showMessage(context, 'Saved');
      return;
    }
    final path = Uri.tryParse(request.url)?.path ?? '';
    final target = await showDialog<SaveTarget>(
      context: context,
      builder: (_) => SaveDialog(
        collections: [for (final c in _store.collections) c.name],
        suggestedName:
            _draftName ?? '${request.method} ${path.isEmpty ? '/' : path}',
      ),
    );
    if (target == null || !mounted) return;
    final ref = switch (target.destination) {
      SaveTarget.standalone => _store.addStandaloneRequest(
        target.name,
        request,
      ),
      SaveTarget.newCollection => _store.addRequest(
        collection: null,
        newCollectionName: target.newCollectionName,
        name: target.name,
        request: request,
      ),
      final index => _store.addRequest(
        collection: index,
        newCollectionName: '',
        name: target.name,
        request: request,
      ),
    };
    setState(() {
      _origin = ref;
      _draft.markSaved();
      _draftName = null;
    });
  }

  void _manageEnvironments() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => EnvironmentsPage(store: _store),
      ),
    );
  }

  /// Hides or shows the docked sidebar; in drawer mode, opens or closes it.
  void _toggleSidebar({required bool docked}) {
    if (docked) {
      setState(() => _sidebarCollapsed = !_sidebarCollapsed);
    } else if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
    } else {
      _scaffold.currentState?.openDrawer();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          // The sidebar is docked when there is room, otherwise a drawer.
          final docked = constraints.maxWidth >= 720;
          _docked = docked;
          final collapsed = docked && _sidebarCollapsed;
          void toggle() => _toggleSidebar(docked: docked);
          final sidebar = Sidebar(
            store: _store,
            selected: _origin,
            onOpen: _open,
            onNewRequest: _newRequest,
            onRemoved: _reconcileTabs,
            onMove: _moveItem,
            onHistory: _openHistory,
            onSpecs: _openSpecs,
            onCollapse: docked ? toggle : null,
          );
          final width = _sidebarWidth + 1;
          return CallbackShortcuts(
            bindings: {
              // Each shortcut works with Command on macOS and Control elsewhere.
              for (final (key, action) in [
                (LogicalKeyboardKey.keyB, toggle),
                (LogicalKeyboardKey.enter, _primary),
                (LogicalKeyboardKey.keyS, _save),
                (LogicalKeyboardKey.keyN, _newRequest),
                (LogicalKeyboardKey.keyO, () => openFile(context)),
                (LogicalKeyboardKey.keyW, () => _closeTab(_active)),
                (LogicalKeyboardKey.keyL, _urlFocus.requestFocus),
                (LogicalKeyboardKey.keyK, () => _openPalette(toggle)),
                (LogicalKeyboardKey.keyP, () => _openPalette(toggle)),
                (LogicalKeyboardKey.period, _stopRunning),
                (LogicalKeyboardKey.slash, () => showShortcuts(context)),
                (LogicalKeyboardKey.equal, () => _zoom(1)),
                (LogicalKeyboardKey.add, () => _zoom(1)),
                (LogicalKeyboardKey.minus, () => _zoom(-1)),
                (LogicalKeyboardKey.digit0, () => _zoom(0)),
                // Reached only outside text fields, which undo typing.
                (LogicalKeyboardKey.keyZ, undoLast),
                // The ninth is the last, however many there are.
                for (final (i, digit) in _digits.indexed)
                  (digit, () => _selectPlace(i == 8 ? _tabs.length - 1 : i)),
              ]) ...{
                SingleActivator(key, meta: true): action,
                SingleActivator(key, control: true): action,
              },
              const SingleActivator(
                LogicalKeyboardKey.keyT,
                meta: true,
                shift: true,
              ): _reopenTab,
              const SingleActivator(
                LogicalKeyboardKey.keyT,
                control: true,
                shift: true,
              ): _reopenTab,
              // The next and previous tab, as browsers have them.
              const SingleActivator(
                LogicalKeyboardKey.tab,
                control: true,
              ): () =>
                  _stepTab(1),
              const SingleActivator(
                LogicalKeyboardKey.tab,
                control: true,
                shift: true,
              ): () =>
                  _stepTab(-1),
              const SingleActivator(
                LogicalKeyboardKey.bracketRight,
                meta: true,
                shift: true,
              ): () =>
                  _stepTab(1),
              const SingleActivator(
                LogicalKeyboardKey.bracketLeft,
                meta: true,
                shift: true,
              ): () =>
                  _stepTab(-1),
            },
            // Holds the focus when no field does, so that the shortcuts
            // work from the moment the window opens.
            child: Focus(
              autofocus: true,
              child: Scaffold(
                key: _scaffold,
                drawer: docked ? null : Drawer(child: SafeArea(child: sidebar)),
                body: SafeArea(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Row(
                        children: [
                          if (docked)
                            // The sidebar keeps its width and slides out of view,
                            // so its contents never reflow while animating.
                            ClipRect(
                              child: AnimatedContainer(
                                key: const Key('sidebar'),
                                // Follows the pointer exactly while dragged.
                                duration: _sidebarDrag != null
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                curve: Curves.easeOut,
                                width: collapsed ? 0 : width,
                                child: OverflowBox(
                                  alignment: Alignment.centerRight,
                                  minWidth: width,
                                  maxWidth: width,
                                  child: ExcludeFocus(
                                    excluding: collapsed,
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: _sidebarWidth,
                                          child: sidebar,
                                        ),
                                        const VerticalDivider(width: 1),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: _main(
                              context,
                              showMenu: !docked || collapsed,
                              onMenu: toggle,
                            ),
                          ),
                        ],
                      ),
                      // The sidebar's edge, to drag it wider or narrower;
                      // a double click puts it back.
                      if (docked && !collapsed)
                        Positioned(
                          left: _sidebarWidth - 2,
                          top: 0,
                          bottom: 0,
                          width: 6,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              key: const Key('sidebar-edge'),
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragUpdate: (details) => setState(
                                () => _sidebarDrag =
                                    (_sidebarWidth + details.delta.dx).clamp(
                                      _sidebarNarrowest.toDouble(),
                                      _sidebarWidest.toDouble(),
                                    ),
                              ),
                              onHorizontalDragEnd: (_) =>
                                  _keepSidebarWidth(_sidebarWidth.round()),
                              onDoubleTap: () => _keepSidebarWidth(280),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// What each request tab currently holds, shown beside its label.
  RequestBadges _badges() => (
    params: [
      for (final line in _params.text.split('\n'))
        if (parseKeyValueLine(line) != null) line,
    ].length,
    headers: _parseHeaders().length,
    body: _isWs || _isGrpc ? _body.text.isNotEmpty : _bodyMode != BodyMode.none,
    auth: _auth != null,
    cookies: _store.cookies.length,
    settings: _settings != null,
    tests: linesOf(_tests.text).length + linesOf(_captures.text).length,
    scripts:
        _draft.preScript.text.trim().isNotEmpty ||
        _draft.postScript.text.trim().isNotEmpty,
  );

  Widget _main(
    BuildContext context, {
    required bool showMenu,
    required VoidCallback onMenu,
  }) {
    final request = RequestEditor(
      section: _tab.section,
      onSectionChanged: (index) => _tab.section = index,
      params: _params,
      headers: _headers,
      variables: _variableNames,
      tests: TestsEditor(
        tests: _tests,
        captures: _captures,
        variables: _variableNames,
      ),
      scripts: ScriptsEditor(
        before: _draft.preScript,
        after: _draft.postScript,
        variables: _variableNames,
      ),
      edits: _edits,
      badges: _badges,
      message: _isGrpc
          ? GrpcComposer(
              controller: _body,
              schema: _grpcSchema,
              method: _grpcMethod,
              protoPath: _protoPath,
              loading: _grpcBusy && _grpcSchema == null,
              onMethod: _grpcSelect,
              onReflect: _grpcLoad,
              onChooseProto: _grpcChooseProto,
              variables: _variableNames,
            )
          : !_isWs
          ? null
          : WsComposer(
              controller: _body,
              connected: _wsOpen,
              onSend: _wsSend,
              variables: _variableNames,
            ),
      body: BodyEditor(
        mode: _bodyMode,
        onModeChanged: _setBodyMode,
        raw: _body,
        rawLanguage: _rawLanguage(),
        variables: _variableNames,
        onRawLanguageChanged: _setRawLanguage,
        urlEncoded: _urlEncoded,
        urlEncodedBulk: _bulk.contains('urlencoded'),
        onUrlEncodedBulkChanged: (bulk) => setState(() {
          bulk ? _bulk.add('urlencoded') : _bulk.remove('urlencoded');
        }),
        formData: FormDataEditor(
          key: ValueKey(_generation),
          fields: _formData,
          onChanged: (fields) {
            _formData = fields;
            _touch();
          },
        ),
        binary: _binary,
        graphql: GraphqlEditor(
          query: _draft.graphqlQuery,
          variables: _draft.graphqlVariables,
          operation: _draft.graphqlOperation,
          onOperationChanged: (name) => setState(() {
            _draft.graphqlOperation = name;
            _touch();
          }),
          schema: _graphql.schemaFor(_url.text),
          variableNames: _variableNames,
          loadingSchema: _graphql.loading != null,
          schemaError: _graphql.error,
          onSchema: _graphqlBrowse,
          onRefreshSchema: _graphqlFetch,
        ),
      ),
      cookies: CookiesTab(store: _store, currentUrl: () => _url.text),
      settings: RequestSettingsEditor(
        // Rebuilt when the app's defaults change, as it shows them.
        key: ValueKey((
          _generation,
          _store.settings.verifySsl,
          _store.settings.followRedirects,
        )),
        settings: _settings,
        app: _store.settings,
        onChanged: (settings) {
          _settings = settings;
          _touch();
        },
      ),
      bulk: _bulk,
      onBulkChanged: (name, bulk) => setState(() {
        bulk ? _bulk.add(name) : _bulk.remove(name);
      }),
      auth: AuthEditor(
        key: ValueKey(_generation),
        auth: _auth,
        // No rebuild of the form needed: it already shows what was typed.
        onChanged: (auth) {
          _auth = auth;
          _touch();
        },
      ),
    );
    final Widget response = _isGrpc
        ? GrpcReplyView(
            reply: _grpcReply,
            error: _grpcError,
            calling: _grpcBusy && _grpcSchema != null,
            receiving: _grpc.receiving,
          )
        : _isWs
        ? WsLogView(
            entries: _wsLog,
            connected: _wsOpen,
            connecting: _wsConnecting,
            onClear: _ws.clearLog,
            onSave: () =>
                exportWsLog(context, (redact) => _ws.har(redact: redact) ?? ''),
            onAnalyse: _wsAnalyse,
          )
        : ResponseView(
            sent: _sent,
            error: _error ?? _store.error,
            errorTitle: _error != null
                ? 'The request could not be sent'
                : 'The workspace could not be read or saved',
            sending: _sending,
            receiving: _http.receiving,
            stopped: _http.stopped,
            sessionSize: _store.session.length,
            onExportSession: () => exportSessionHar(context, _store),
            onCompare: _compare,
          );
    // A text label needs room; below that the icon alone has to do.
    final roomy = MediaQuery.sizeOf(context).width >= 1000;

    final editor = Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(showMenu ? 4 : 16, 8, 12, 0),
          child: Row(
            children: [
              if (showMenu)
                IconButton(
                  key: const Key('show-sidebar'),
                  tooltip: 'Show sidebar (${shortcutModifier}B)',
                  icon: const Icon(Icons.menu),
                  onPressed: onMenu,
                ),
              Expanded(
                child: ListenableBuilder(
                  listenable: _edits,
                  builder: (context, _) => RequestTitle(
                    // A name being typed belongs to the request it was typed for.
                    key: ValueKey(_generation),
                    name: _name,
                    collection: _collectionName,
                    dirty: _dirty,
                    onRename: _rename,
                  ),
                ),
              ),
              IconButton(
                key: const Key('palette'),
                tooltip: 'Find anything (${shortcutModifier}K)',
                iconSize: 20,
                icon: const Icon(Icons.search),
                onPressed: () => _openPalette(onMenu),
              ),
              const SizedBox(width: 4),
              EnvironmentPicker(store: _store, onManage: _manageEnvironments),
              // A Mac has these in its menu bar.
              if (defaultTargetPlatform != TargetPlatform.macOS)
                AppMenuButton(commands: _commands),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: SizedBox(
            height: 42,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: UrlBar(
                    method: _method,
                    onMethodChanged: _setMethod,
                    controller: _url,
                    focusNode: _urlFocus,
                    onSubmitted: () => _isWs ? _wsConnect() : _primary(),
                    onCurl: _pasteCurl,
                  ),
                ),
                const SizedBox(width: 8),
                if (_isWs && (_wsOpen || _wsConnecting))
                  FilledButton.tonal(
                    key: const Key('send'),
                    onPressed: _wsDisconnect,
                    child: Text(_wsOpen ? 'Disconnect' : 'Cancel'),
                  )
                else if (_isWs)
                  FilledButton(
                    key: const Key('send'),
                    onPressed: _wsConnect,
                    child: const Text('Connect'),
                  )
                else if (_isGrpc)
                  _grpc.calling
                      ? FilledButton.tonal(
                          key: const Key('send'),
                          onPressed: _grpc.stop,
                          child: const Text('Stop'),
                        )
                      : FilledButton(
                          key: const Key('send'),
                          onPressed: _grpcBusy ? null : _grpcInvoke,
                          child: const Text('Invoke'),
                        )
                else if (_sending)
                  Tooltip(
                    message:
                        '${_http.receiving ? 'Stop' : 'Cancel'} '
                        '($shortcutModifier.)',
                    child: FilledButton.tonal(
                      key: const Key('send'),
                      onPressed: _cancel,
                      // A response that is arriving is kept as far as it got.
                      child: Text(_http.receiving ? 'Stop' : 'Cancel'),
                    ),
                  )
                else
                  Tooltip(
                    message: 'Send ($shortcutModifier↵)',
                    child: FilledButton(
                      key: const Key('send'),
                      onPressed: _send,
                      child: const Text('Send'),
                    ),
                  ),
                if (!_isWs && !_isGrpc) ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message: 'Code: curl, JavaScript, Python and more',
                    child: OutlinedButton(
                      key: const Key('code'),
                      onPressed: _showCode,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 42),
                      ),
                      child: const Icon(Icons.code, size: 18),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Save request (${shortcutModifier}S)',
                  child: roomy
                      ? OutlinedButton.icon(
                          key: const Key('save'),
                          onPressed: _save,
                          icon: const Icon(Icons.save_outlined, size: 18),
                          label: const Text('Save'),
                        )
                      : OutlinedButton(
                          key: const Key('save'),
                          onPressed: _save,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(44, 42),
                          ),
                          child: const Icon(Icons.save_outlined, size: 18),
                        ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SplitView(
              axis: responseAxis(_store.settings.layout, constraints.maxWidth),
              fraction: _split ?? _store.settings.splitPercent / 100,
              onChanged: (fraction) => setState(() => _split = fraction),
              // Kept once the drag ends, for the next launch.
              onChangeEnd: (fraction) => _store.updateSettings(
                _store.settings.copyWith(
                  splitPercent: (fraction * 100).round().clamp(10, 90),
                ),
              ),
              first: request,
              second: response,
            ),
          ),
        ),
      ],
    );
    return Column(
      children: [
        ListenableBuilder(
          listenable: _edits,
          builder: (context, _) => TabStrip(
            tabs: _tabLabels(),
            active: _active,
            onSelect: _selectTab,
            onClose: _closeTab,
            onNew: _newRequest,
            onCloseOthers: (index) => _closeTabs([
              for (final (i, tab) in _tabs.indexed)
                if (i != index) tab,
            ]),
            onCloseAfter: (index) => _closeTabs(_tabs.sublist(index + 1)),
            onDuplicate: _duplicateTab,
            onMove: _moveTab,
            onReopen: _closed.isEmpty ? null : _reopenTab,
          ),
        ),
        const Divider(height: 1),
        // Everything below the strip belongs to the tab showing, and is
        // built afresh for another so that nothing typed leaks across.
        Expanded(
          child: KeyedSubtree(key: ValueKey(_tab.id), child: editor),
        ),
      ],
    );
  }
}

/// The keys that pick a tab by its place, the first nine.
const _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];
