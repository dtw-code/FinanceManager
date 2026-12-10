import 'package:flutter/material.dart';

import 'package:expense_tracker/models/expense.dart';
import 'package:expense_tracker/models/expense_group.dart';
import 'package:expense_tracker/widgets/expenses_item.dart';

/// The month's expenses.
///
/// Deleting one is a tap, not a swipe. A swipe is invisible until somebody
/// already knows it is there, it commits the moment the finger leaves the
/// screen, and the only thing standing between a stray horizontal drag and
/// a deleted record was the undo snackbar. So a single tap moves the card
/// aside and shows a delete button next to it: the control is on the
/// screen, it says what it does, and nothing happens until it is pressed.
///
/// Only one card is ever open, because two open cards would be two
/// different answers to "which one am I deleting".
class ExpenseList extends StatefulWidget {
  const ExpenseList({
    super.key,
    required this.expenses,
    required this.removeExpense,
    required this.catalog,
    this.selectedIds = const {},
    this.onItemTap,
    this.onItemDoubleTap,
    this.onItemLongPress,
  });

  final List<Expense> expenses;
  final TagCatalog catalog;
  final void Function(Expense expense) removeExpense;
  final Set<String> selectedIds;
  final void Function(Expense expense)? onItemTap;
  final void Function(Expense expense)? onItemDoubleTap;
  final void Function(Expense expense)? onItemLongPress;

  bool get isSelectionMode => onItemTap != null;

  @override
  State<ExpenseList> createState() => _ExpenseListState();
}

class _ExpenseListState extends State<ExpenseList> {
  /// The one card showing its delete button, if any.
  String? _revealedId;

  @override
  void didUpdateWidget(ExpenseList oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Selection mode owns the tap, so an open card has to close; and a card
    // whose expense is gone cannot stay open.
    final revealed = _revealedId;
    if (revealed == null) return;
    final stillThere = widget.expenses.any((expense) => expense.id == revealed);
    if (widget.isSelectionMode || !stillThere) {
      _revealedId = null;
    }
  }

  void _toggle(Expense expense) {
    setState(() {
      _revealedId = _revealedId == expense.id ? null : expense.id;
    });
  }

  void _close() {
    if (_revealedId == null) return;
    setState(() => _revealedId = null);
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollStartNotification>(
      // Scrolling away from an open card is a clear enough "not that one".
      onNotification: (notification) {
        _close();
        return false;
      },
      child: ListView.builder(
        itemCount: widget.expenses.length,
        itemBuilder: (ctx, index) {
          final expense = widget.expenses[index];
          final isSelected = widget.selectedIds.contains(expense.id);
          final onItemTap = widget.onItemTap;

          return _ExpenseRow(
            expense: expense,
            catalog: widget.catalog,
            isSelected: isSelected,
            revealed: !widget.isSelectionMode && _revealedId == expense.id,
            // In selection mode a tap picks the expense; otherwise it opens
            // and closes the delete button.
            onTap: onItemTap != null
                ? () => onItemTap(expense)
                : () => _toggle(expense),
            onDoubleTap: widget.onItemDoubleTap == null
                ? null
                : () => widget.onItemDoubleTap!(expense),
            onLongPress: widget.onItemLongPress == null
                ? null
                : () => widget.onItemLongPress!(expense),
            onDelete: () {
              _close();
              widget.removeExpense(expense);
            },
          );
        },
      ),
    );
  }
}

/// One card, with the room for its delete button opening beside it.
///
/// The card is not slid sideways and the button is not underneath it:
/// the row simply gives the button width, and the card — which is the
/// flexible part of the row — narrows by exactly that much. So nothing
/// overflows while the animation runs, at any width.
class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({
    required this.expense,
    required this.catalog,
    required this.isSelected,
    required this.revealed,
    required this.onTap,
    required this.onDelete,
    this.onDoubleTap,
    this.onLongPress,
  });

  final Expense expense;
  final TagCatalog catalog;
  final bool isSelected;
  final bool revealed;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;

  /// How much room the button takes when it is fully open.
  static const double _actionWidth = 56;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: revealed ? 1 : 0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, open, _) {
        return Row(
          children: [
            Expanded(
              child: ExpenseItem(
                expense,
                catalog: catalog,
                isSelected: isSelected,
                onTap: onTap,
                onDoubleTap: onDoubleTap,
                onLongPress: onLongPress,
              ),
            ),
            // widthFactor rather than a width, so the child is laid out at
            // its natural size and clipped to whatever is open so far.
            ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: open,
                child: Opacity(
                  opacity: open,
                  child: SizedBox(
                    width: _actionWidth,
                    child: Padding(
                      // Lines the button up inside the margin the card
                      // would otherwise have used on its right.
                      padding: const EdgeInsets.only(right: 16),
                      child: IconButton(
                        tooltip: 'Delete expense',
                        // An unopened button is not reachable by touch or
                        // by a screen reader.
                        onPressed: revealed ? onDelete : null,
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          backgroundColor: theme.colorScheme.errorContainer,
                          foregroundColor: theme.colorScheme.onErrorContainer,
                        ),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
