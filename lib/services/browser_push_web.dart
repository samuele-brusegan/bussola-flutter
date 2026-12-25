import 'dart:js_interop';

@JS('bussolaClearPush')
external JSPromise<JSBoolean> _clear();
Future<void> clearPush() async {
  await _clear().toDart;
}

@JS('bussolaSyncPush')
external JSPromise<JSBoolean> _sync(JSString data);
@JS('bussolaRequestPush')
external JSPromise<JSBoolean> _request();
Future<bool> requestPush() async => (await _request().toDart).toDart;
Future<bool> syncPush(String data) async =>
    (await _sync(data.toJS).toDart).toDart;
