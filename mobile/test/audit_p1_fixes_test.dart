import 'package:flutter_test/flutter_test.dart';
import 'package:gps_parking/core/i18n/parking_strings.dart';
import 'package:gps_parking/domain/models/parking_models.dart';
import 'package:gps_parking/services/geocode_service.dart';
import 'package:gps_parking/services/parking_cloud_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('GPS_Parking Mobile P1 Audit Remediation', () {
    test('buildLoginUrl includes Login CSRF state and exchangeLinkCode blocks state mismatch before network', () async {
      var networkCalled = false;
      final client = MockClient((_) async {
        networkCalled = true;
        return http.Response('{}', 200);
      });
      final cloud = ParkingCloudService(
        baseUrl: 'https://parking.example.com',
        httpClient: client,
      );

      final url = cloud.buildLoginUrl(state: 'nonce_parking_1234', lang: AppLang.en);
      expect(url, contains('mobileLogin=1'));
      expect(url, contains('lang=en'));
      expect(url, contains('state=nonce_parking_1234'));

      await expectLater(
        () => cloud.exchangeLinkCode(
          'ABC123',
          expectedState: 'nonce_parking_1234',
          receivedState: 'tampered_9999',
          lang: AppLang.pt,
        ),
        throwsA(
          isA<ParkingCloudException>()
              .having((e) => e.code, 'code', 'CSRF_STATE_MISMATCH')
              .having((e) => e.message, 'message', contains('estado de segurança inválido')),
        ),
      );
      expect(networkCalled, isFalse);
    });

    test('GeocodeService localizes error messages cleanly across ES, EN, and PT', () async {
      final svc = GeocodeService(
        httpClient: MockClient((_) async => http.Response('[]', 200)),
        enableRateLimitDelay: false,
      );
      addTearDown(svc.dispose);

      final shortEn = await svc.search(
        query: 'ab',
        barrios: const <BarrioIndexItem>[],
        offlineMode: false,
        lang: AppLang.en,
      );
      expect(shortEn.status, GeocodeStatus.tooShort);
      expect(shortEn.message, contains('at least 3 letters'));

      final offlinePt = await svc.search(
        query: 'Av Corrientes 1234',
        barrios: const <BarrioIndexItem>[],
        offlineMode: true,
        lang: AppLang.pt,
      );
      expect(offlinePt.status, GeocodeStatus.offlineUnavailable);
      expect(offlinePt.message, contains('Modo offline ativo'));

      final notFoundEn = await svc.search(
        query: 'Calle Inexistente 9999',
        barrios: const <BarrioIndexItem>[],
        offlineMode: false,
        lang: AppLang.en,
      );
      expect(notFoundEn.status, GeocodeStatus.notFound);
      expect(notFoundEn.message, contains('Could not find'));
    });
  });
}
