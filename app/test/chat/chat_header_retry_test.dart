// A failed remote host must be retryable from the title pill itself: after a
// long background gap the link reports a generic, non-retryable failure, so
// nothing in the link layer will come back on its own.

import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/ui/chat/chat_header.dart';
import 'package:dsh_app/ui/chat/chat_screen.dart';
import 'package:dsh_app/ui/common/status_dot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

const _host = HostRef.relay('bogon');

final _failed = HostLinkStatus(
  HostLinkPhase.failed,
  error: const HostLinkError(HostLinkErrorKind.other, '远程连接失败', retryable: false),
);

class _RemoteHost extends ActiveHostController {
  @override
  HostRef build() => _host;
}

class _RetrySpy extends RemoteConnectionController {
  _RetrySpy(this.retries) : super(_host);

  final List<HostRef> retries;

  @override
  Future<HostConnection?> build() async => null;

  @override
  void retry() => retries.add(host);
}

void main() {
  testWidgets('the failed title pill shows the reason and a retry that is tapped', (tester) async {
    var taps = 0;
    usePhoneView(tester);
    await tester.pumpWidget(
      testApp(
        ChatHeader(
          title: '反编译二维码',
          status: const HeaderStatus(StatusTone.error, '连接失败'),
          detail: 'bogon',
          onStatusRetry: () => taps++,
        ),
        overrides: ChatHarness().overrides,
      ),
    );
    await pumpFrames(tester);

    expect(find.text('连接失败'), findsOneWidget);
    expect(find.textContaining('bogon'), findsOneWidget);
    final retry = find.byKey(const ValueKey('chat-status-retry'));
    expect(find.descendant(of: find.byKey(const ValueKey('chat-title-pill')), matching: retry), findsOneWidget);
    await tester.tap(retry);
    await tester.pump();
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping retry in the chat header rebuilds the failed host connection', (tester) async {
    final retries = <HostRef>[];
    final harness = ChatHarness(
      connected: false,
      extra: [
        activeHostProvider.overrideWith(_RemoteHost.new),
        hostLinkStatusProvider(_host).overrideWith((ref) => Stream.value(_failed)),
        remoteConnectionProvider(_host).overrideWith(() => _RetrySpy(retries)),
      ],
    );
    usePhoneView(tester);
    mockClipboard(tester);
    await tester.pumpWidget(testApp(const ChatScreen(), overrides: harness.overrides));
    await pumpFrames(tester);

    expect(find.text('连接失败'), findsWidgets);
    expect(find.byKey(const ValueKey('chat-status-retry')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-status-retry')));
    await tester.pump();
    expect(retries, [_host]);
    expect(tester.takeException(), isNull);
  });
}
