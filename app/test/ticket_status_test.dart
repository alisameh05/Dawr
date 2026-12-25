import 'package:dawr/core/core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only a Waiting or Called Ticket can be canceled', () {
    expect(TicketStatus.values.where((status) => status.canBeCanceled), [
      TicketStatus.waiting,
      TicketStatus.called,
    ]);
  });
}
