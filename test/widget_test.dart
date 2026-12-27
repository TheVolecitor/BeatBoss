import 'package:beatboss/core/services/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('UpdateService.compareSemver orders versions accurately', () {
    expect(UpdateService.compareSemver('2.1.0', '2.0.9'), greaterThan(0));
    expect(UpdateService.compareSemver('2.1.0', '2.1.0'), 0);
    expect(UpdateService.compareSemver('2.0.9', '2.1.0'), lessThan(0));
  });
}
