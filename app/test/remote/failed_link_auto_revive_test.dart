import 'dart:async';

import 'package:dsh_app/remote/relay/relay_backend.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_relay.dart';

class _NotifyingRelay extends FakeRelayBackend {
  _NotifyingRelay() : super(user: sampleRelayUser);

  RelayStateCallback? stateChanged;

  @override
  Future<DshClient> connectHost(RelayHost host, {RelayStateCallback? onState}) async {
    stateChanged = onState;
    return super.connectHost(host, onState: onState);
  }
}

void main() {
  testWidgets('a retryable terminal failure restarts twice on a timer, then stops', (tester) async {
    const dropped = HostLinkError(HostLinkErrorKind.unreachable, '断开', retryable: true);
    final backend = _NotifyingRelay();
    final container = ProviderContainer(
      overrides: [
        relayBackendProvider.overrideWithValue(backend),
        networkKicksProvider.overrideWithValue(const Stream<void>.empty()),
      ],
    );
    const target = HostRef.relay('mac');
    final subscription = container.listen(hostLinkProvider(target), (_, _) {});
    addTearDown(subscription.close);
    addTearDown(container.dispose);
    final link = container.read(hostLinkProvider(target))!;
    addTearDown(link.close);

    final client = await link.open();
    addTearDown(client.close);

    backend.stateChanged!(RelayConnectionState.failed, dropped);
    expect(link.status.phase, HostLinkPhase.failed);

    await tester.pump(const Duration(seconds: 31));
    expect(backend.reconnected, [client], reason: '第一次自动重连无需手动点重试');

    backend.stateChanged!(RelayConnectionState.failed, dropped);
    await tester.pump(const Duration(seconds: 61));
    expect(backend.reconnected, [client, client], reason: '第二次自动重连退避翻倍');

    backend.stateChanged!(RelayConnectionState.failed, dropped);
    await tester.pump(const Duration(seconds: 121));
    expect(backend.reconnected, hasLength(2), reason: '有界：不再无限重试');
  });

  testWidgets('a non-retryable failure stays put until the person retries', (tester) async {
    const refused = HostLinkError(HostLinkErrorKind.other, '版本不匹配', retryable: false);
    final backend = _NotifyingRelay();
    final container = ProviderContainer(
      overrides: [
        relayBackendProvider.overrideWithValue(backend),
        networkKicksProvider.overrideWithValue(const Stream<void>.empty()),
      ],
    );
    const target = HostRef.relay('mac');
    final subscription = container.listen(hostLinkProvider(target), (_, _) {});
    addTearDown(subscription.close);
    addTearDown(container.dispose);
    final link = container.read(hostLinkProvider(target))!;
    addTearDown(link.close);
    final client = await link.open();
    addTearDown(client.close);

    backend.stateChanged!(RelayConnectionState.failed, refused);
    await tester.pump(const Duration(seconds: 121));
    expect(link.status.phase, HostLinkPhase.failed);
    expect(backend.reconnected, isEmpty);
  });

  testWidgets('resuming reopens a dropped tunnel', (tester) async {
    final backend = _NotifyingRelay();
    final kicks = StreamController<void>.broadcast(sync: true);
    final container = ProviderContainer(
      overrides: [
        relayBackendProvider.overrideWithValue(backend),
        networkKicksProvider.overrideWithValue(kicks.stream),
      ],
    );
    const target = HostRef.relay('mac');
    final subscription = container.listen(hostLinkProvider(target), (_, _) {});
    addTearDown(subscription.close);
    addTearDown(kicks.close);
    addTearDown(container.dispose);
    final link = container.read(hostLinkProvider(target))!;
    addTearDown(link.close);
    final first = await link.open();
    addTearDown(first.close);

    backend.stateChanged!(RelayConnectionState.disconnected, null);
    expect(link.status.phase, HostLinkPhase.idle);
    kicks.add(null);
    await tester.pump();
    await tester.pump();
    expect(backend.connected, hasLength(2), reason: '回到前台自动重开断开的隧道');
  });

  testWidgets('a kick already retrying cancels the pending timed revival', (tester) async {
    const dropped = HostLinkError(HostLinkErrorKind.unreachable, '断开', retryable: true);
    final backend = _NotifyingRelay();
    final kicks = StreamController<void>.broadcast(sync: true);
    final container = ProviderContainer(
      overrides: [
        relayBackendProvider.overrideWithValue(backend),
        networkKicksProvider.overrideWithValue(kicks.stream),
      ],
    );
    const target = HostRef.relay('mac');
    final subscription = container.listen(hostLinkProvider(target), (_, _) {});
    addTearDown(subscription.close);
    addTearDown(kicks.close);
    addTearDown(container.dispose);
    final link = container.read(hostLinkProvider(target))!;
    addTearDown(link.close);
    final client = await link.open();
    addTearDown(client.close);

    backend.stateChanged!(RelayConnectionState.failed, dropped);
    kicks.add(null);
    await tester.pump();
    await tester.pump();
    expect(backend.reconnected, [client]);

    await tester.pump(const Duration(seconds: 61));
    expect(backend.reconnected, hasLength(1), reason: '网络变化的即时重试取代了待触发的定时重试');

    backend.stateChanged!(RelayConnectionState.failed, dropped);
    await tester.pump(const Duration(seconds: 61));
    expect(backend.reconnected, hasLength(2), reason: '下一次失败仍有剩余的有界重试');
  });
}
