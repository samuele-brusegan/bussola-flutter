import 'package:flutter_test/flutter_test.dart';
import 'package:bussola/widgets/active_journey.dart';
import 'package:bussola/models/models.dart';
import 'package:bussola/services/notifications_service.dart';

void main() {
  test('Window crossing midnight uses the weekday when monitoring began', () {
    final prefs = {
      'days': [7],
      'from': '22:00',
      'to': '01:00',
    };
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 27, 22)),
      isTrue,
    );
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 28, 0, 59)),
      isTrue,
    );
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 28, 1)),
      isFalse,
    );
    expect(
      NotificationsService.windowOpen(prefs, DateTime(2026, 12, 27, 0, 30)),
      isFalse,
    );
  });
  test(
    'Stop-specific delay carries through a walk and reduces transfer time',
    () {
      final route = PlannedRoute.fromJson({
        'legs': [
          {
            'trip_id': '1',
            'departure_time': '23:35',
            'arrival_time': '23:58',
            'destination_id': '9',
          },
          {
            'type': 'walking',
            'departure_time': '23:58',
            'arrival_time': '00:03',
          },
          {'trip_id': '2', 'departure_time': '24:10', 'arrival_time': '24:24'},
        ],
      });
      final steps = journeySteps(route, {
        '1': {
          'predictions': [
            {'id': 9, 'delay': 360},
          ],
        },
        '2': {'status': 'cancelled'},
      });
      expect(steps.first.end, 1444);
      expect(steps[1].begin, 1444);
      expect(steps[1].end, 1449);
      expect(steps.last.begin - steps.last.ready, 1);
      expect(steps.last.cancelled, isTrue);
    },
  );
}
