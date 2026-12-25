import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

class ProcessingWorker {
  web.Worker? _worker;
  Completer<List<Object?>>? _pending;

  Future<List<Object?>> run(List<Object?> request) async {
    if (_pending != null) throw StateError('A browser job is already running');
    final worker = _worker ??= _createWorker();
    final pending = Completer<List<Object?>>();
    _pending = pending;
    try {
      worker.postMessage(request.jsify());
      return await pending.future;
    } finally {
      _pending = null;
    }
  }

  web.Worker _createWorker() =>
      web.Worker(
          Uri.parse(
            web.document.baseURI,
          ).resolve('processing_worker.js').toString().toJS,
        )
        ..onmessage = ((web.MessageEvent event) {
          final pending = _pending;
          if (pending == null || pending.isCompleted) return;
          final response = event.data.dartify() as List<Object?>;
          pending.complete(response);
        }).toJS
        ..onerror = ((web.Event event) {
          final pending = _pending;
          if (pending != null && !pending.isCompleted) {
            pending.completeError(
              StateError('Unable to run browser processing.'),
            );
          }
          _worker?.terminate();
          _worker = null;
        }).toJS;

  void close() {
    _worker?.terminate();
    _worker = null;
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(StateError('Browser processing was closed.'));
    }
  }
}
