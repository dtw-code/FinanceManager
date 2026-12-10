import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:expense_tracker/models/expense.dart';
import 'package:expense_tracker/widgets/expenses_item.dart';
import 'package:expense_tracker/widgets/expenses_list.dart';

import '../support/money_fixture.dart';

/// Deleting an expense from the list.
///
/// It used to be a swipe, which is invisible until you know it is there and
/// commits the moment the finger lifts. It is now a tap that opens a delete
/// button beside the card, so the control is on screen and nothing happens
/// until it is pressed.
void main() {
  final catalog = testCatalog();

  Expense expenseNamed(String title) => Expense(
    id: 'e-$title',
    title: title,
    amount: 25,
    date: DateTime(2026, 12, 12),
    tagId: 'tag_groceries',
  );

  final expenses = [expenseNamed('Munch'), expenseNamed('Chai')];

  Future<List<Expense>> pumpList(
    WidgetTester tester, {
    void Function(Expense expense)? onItemTap,
  }) async {
    final deleted = <Expense>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExpenseList(
            expenses: expenses,
            catalog: catalog,
            removeExpense: deleted.add,
            onItemTap: onItemTap,
          ),
        ),
      ),
    );
    return deleted;
  }

  /// The delete buttons that can actually be pressed.
  ///
  /// A closed card's button is still in the tree, clipped to no width and
  /// disabled, so it is unreachable by touch and by a screen reader. What
  /// matters is which ones are live.
  Finder deleteButtons() => find.byWidgetPredicate(
    (widget) => widget is IconButton && widget.onPressed != null,
  );

  testWidgets('nothing is swipeable any more', (tester) async {
    await pumpList(tester);
    expect(find.byType(Dismissible), findsNothing);
  });

  testWidgets('a tap opens a delete button beside that card', (tester) async {
    await pumpList(tester);
    expect(deleteButtons(), findsNothing);

    await tester.tap(find.text('Munch'));
    await tester.pumpAndSettle();

    // One card is open, so there is exactly one button to press.
    expect(deleteButtons(), findsOneWidget);
  });

  testWidgets('the card narrows rather than overflowing', (tester) async {
    await pumpList(tester);
    final before = tester.getSize(find.byType(ExpenseItem).first).width;

    await tester.tap(find.text('Munch'));
    await tester.pumpAndSettle();

    final after = tester.getSize(find.byType(ExpenseItem).first).width;
    expect(after, lessThan(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing is deleted until the button is pressed', (
    tester,
  ) async {
    final deleted = await pumpList(tester);

    await tester.tap(find.text('Munch'));
    await tester.pumpAndSettle();
    expect(deleted, isEmpty);

    await tester.tap(deleteButtons());
    await tester.pumpAndSettle();
    expect(deleted.single.title, 'Munch');
  });

  testWidgets('tapping the same card again closes it', (tester) async {
    await pumpList(tester);

    await tester.tap(find.text('Munch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Munch'));
    await tester.pumpAndSettle();

    expect(deleteButtons(), findsNothing);
  });

  testWidgets('opening another card closes the first', (tester) async {
    await pumpList(tester);

    await tester.tap(find.text('Munch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chai'));
    await tester.pumpAndSettle();

    expect(deleteButtons(), findsOneWidget);
  });

  testWidgets('in selection mode the tap picks instead', (tester) async {
    final picked = <Expense>[];
    await pumpList(tester, onItemTap: picked.add);

    await tester.tap(find.text('Munch'));
    await tester.pumpAndSettle();

    expect(picked.single.title, 'Munch');
    expect(deleteButtons(), findsNothing);
  });
}
