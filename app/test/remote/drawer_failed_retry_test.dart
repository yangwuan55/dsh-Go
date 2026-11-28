// A failed remote host must leave a visible, working way back in the drawer,
// even when the link itself marked the error "not retryable" (the generic
// 远程连接失败 reported after a long background gap).

import 'package:dsh_app/runtime/runtime_state.dart';
import 'package:dsh_app/state/connection_state.dart';
import 'package:dsh_app/state/hosts_state.dart';
import 'package:dsh_app/state/sessions_state.dart';
import 'package:dsh_app/ui/shell/home_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../shell/golden_harness.dart';

const _host = HostRef.ssh('ssh-test');

final _failed = HostLinkStatus(
  HostLinkPhase.failed,
  error: const HostLinkError(HostLinkErrorKind.other, '远程连接失败', retryable: false),
);

class _ActiveHost extends ActiveHostController {
  @override
  HostRef build() => _host;
}

class _RetryConnection extends RemoteConnectionController {
  _RetryConnection(this.retries) : super(_host);

  final List<HostRef> retries;

  @override
  Future<HostConnection?> build() async => null;

  @override
  void retry() => retries.add(host);
}

void main() {
  testWidgets('drawer failure shows a retry that rebuilds the connection', (tester) async {
    final retries = <HostRef>[];
    usePhoneSurface(tester);
    await tester.pumpWidget(
      goldenApp(
        brightness: Brightness.light,
        home: HomeShell(chatBuilder: (_) => const SizedBox.expand(), initiallyOpen: true),
        overrides: [
          activeHostProvider.overrideWith(_ActiveHost.new),
          hostNameProvider.overrideWith((ref, host) => 'bogon'),
          hostLinkStatusProvider.overrideWith((ref, host) => Stream.value(_failed)),
          remoteConnectionProvider(_host).overrideWith(() => _RetryConnection(retries)),
          sessionsProvider.overrideWith(() => FakeSessions(const [])),
          networkKicksProvider.overrideWithValue(const Stream.empty()),
          localRuntimeProvider.overrideWith(
            () => FakeRuntime(const LocalRuntimeState(loaded: true, status: runningStatus)),
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('连不上「bogon」'), findsOneWidget);
    expect(find.text('远程连接失败'), findsOneWidget);
    final retry = find.widgetWithText(OutlinedButton, '重试');
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pump();
    expect(retries, [_host]);
  });
}
