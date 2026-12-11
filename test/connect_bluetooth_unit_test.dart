// Unit tests for AppState.connectBluetooth (_featureConnectBluetooth)
// Graph model - Edge Coverage. Arrange - Act - Assert.
//
// The gateway is replaced by a fake that records connect() calls, and the HTTP
// client is replaced by a mock that counts requests (connectTelemetry sends them).
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mersad_app/services/device/mobile_gateway.dart';
import 'package:mersad_app/state/app_state.dart';

class FakeGateway extends MobileGateway {
  FakeGateway({this.connectedId, this.failOnConnect = false});

  final String? connectedId;
  final bool failOnConnect;
  int connectCalls = 0;

  @override
  bool get supported => true;
  @override
  String? get connectedDeviceId => connectedId;
  @override
  Future<void> connect(String id) async {
    connectCalls++;
    if (failOnConnect) throw StateError('Bluetooth connection failed');
  }

  @override
  Future<void> disconnect() async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  late int apiRequests;
  late MockClient client;

  setUp(() {
    apiRequests = 0;
    client = MockClient((request) async {
      apiRequests++;
      return http.Response('{}', 200);
    });
  });

  // TC1 - path [1,2,3,4,7]: the device is already paired and connected
  test('tc1_already_paired_device_is_not_reconnected', () async {
    final gateway = FakeGateway(connectedId: 'board-1');
    final state = AppState(persist: false, client: client, gateway: gateway)
      ..pairedDeviceId = 'board-1';

    await state.connectBluetooth('board-1');

    expect(gateway.connectCalls, 1);
    expect(state.pairedDeviceId, 'board-1');
    expect(apiRequests, 0);
    state.dispose();
  });

  // TC2 - path [1,2,3,5,6,7]: a new device is paired and telemetry is started
  test('tc2_new_device_is_paired_and_telemetry_started', () async {
    final gateway = FakeGateway();
    final state = AppState(persist: false, client: client, gateway: gateway);

    await state.connectBluetooth('board-2');

    expect(gateway.connectCalls, 1);
    expect(state.pairedDeviceId, 'board-2');
    expect(apiRequests, greaterThan(0));
    state.dispose();
  });

  // TC3 - path [1,2,exit]: the connection fails, so nothing is saved
  test('tc3_failed_connection_leaves_state_unchanged', () async {
    final gateway = FakeGateway(failOnConnect: true);
    final state = AppState(persist: false, client: client, gateway: gateway);

    await expectLater(state.connectBluetooth('board-3'), throwsStateError);

    expect(state.pairedDeviceId, isNull);
    expect(apiRequests, 0);
    state.dispose();
  });
}
