import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fz_api_handling/fz_api_handling.dart';
import 'package:riverpod/riverpod.dart';

/// Lets pending microtasks (provider bodies, cancellation callbacks) and
/// Riverpod's scheduled rebuilds run to completion.
Future<void> settle(ProviderContainer container) async {
  await Future<void>.delayed(Duration.zero);
  await container.pump();
  await Future<void>.delayed(Duration.zero);
}

DioException providerCancelled() {
  return DioException(
    requestOptions: RequestOptions(path: 'test'),
    type: DioExceptionType.cancel,
    error: 'PROVIDER CANCELLED',
  );
}

void main() {
  test('a superseded build that fails late must not cancel the current build request', () async {
    // A dependency that stays loading until the test releases it, so the subject's first
    // build is guaranteed to be in flight.
    final depGate = Completer<int>();
    final dep = ApiProvider<int>(() => ApiState((_) => depGate.future));

    var runs = 0;
    final tokens = <CancelToken>[];
    final requestCompleters = <Completer<int>>[];

    // Mimics a Dio request tied to a CancelToken. The first run's cancellation is delivered
    // late, on purpose: a real transport can surface it after the provider has already rebuilt
    // (retry delays, queued requests, event-loop backlog).
    Future<int> request(CancelToken token, {required bool failOnCancel}) {
      final completer = Completer<int>();
      if (failOnCancel) {
        token.whenCancel.then((e) {
          if (!completer.isCompleted) completer.completeError(e, e.stackTrace);
        });
      }
      requestCompleters.add(completer);
      return completer.future;
    }

    final subject = ApiProvider<int>(
      () => ApiState((apiState) async {
        final run = ++runs;
        final depFuture = apiState.watch(dep);
        final token = CancelToken();
        tokens.add(token);
        apiState.addCancelToken(token);
        final requestFuture = request(token, failOnCancel: run != 1);
        final results = await Future.wait<dynamic>([depFuture, requestFuture]);
        return results[1] as int;
      }),
    );

    final container = ProviderContainer.test();
    final subscription = container.listen(subject, (_, _) {});
    addTearDown(subscription.close);

    await settle(container);
    expect(runs, 1);

    // Completing the dependency rebuilds the subject while its first request is still in flight,
    // which is the cold-start sequence of EtProvider.treeByEt.
    depGate.complete(1);
    await settle(container);

    expect(runs, 2, reason: 'the dependency completing must rebuild the subject');
    expect(tokens, hasLength(2));
    expect(tokens[0].isCancelled, isTrue, reason: 'the rebuild cancels the previous request');

    // The superseded build now reports the provider cancellation, after the current build has
    // registered its own token. Before the fix, its catch called cancel() on the shared token
    // list and killed the current request, leaving the provider in AsyncLoading forever.
    requestCompleters[0].completeError(providerCancelled());
    await settle(container);

    // This is the reported symptom: still loading with its own request gone.
    expect(container.read(subject), isA<AsyncLoading<int>>());
    if (!requestCompleters[1].isCompleted) requestCompleters[1].complete(2);
    await settle(container);

    expect(tokens[1].isCancelled, isFalse, reason: 'the superseded build must not cancel the live request');
    expect(container.read(subject), isA<AsyncData<int>>());
    expect(container.read(subject).value, 2);
  });

  test('a disposed ApiState build cancels tokens it registers after disposal', () async {
    final gate = Completer<void>();
    final token = CancelToken();

    final subject = ApiProvider<int>(
      () => ApiState((apiState) async {
        await gate.future;
        // Runs after the provider was disposed. ref.onDispose already ran, so nothing else can
        // cancel this token.
        apiState.addCancelToken(token);
        throw StateError('resumed after disposal');
      }),
    );

    final container = ProviderContainer.test();
    final subscription = container.listen(subject, (_, _) {});
    addTearDown(subscription.close);

    await settle(container);
    subscription.close();
    await settle(container);

    gate.complete();
    await settle(container);

    expect(token.isCancelled, isTrue);
  });
}
