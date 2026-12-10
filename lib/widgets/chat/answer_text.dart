/// Renders an answer the way the model wrote it.
///
/// Models write markdown whether or not anyone asked them to: `**Rs 1,615**`
/// for the figure that matters, a dash list for three options. Shown as
/// plain text the asterisks are noise, and the one number the answer is
/// about stops standing out — which is the part of the formatting that was
/// actually doing work.
///
/// This is a deliberately small subset: bold, italic, inline code, bullet
/// and numbered lines, blank-line paragraphs, and pipe tables. No links,
/// no images, no HTML. A model answering a question about money has no use
/// for them, and every construct supported is one more thing to get wrong
/// while a half-finished sentence is streaming in.
///
/// Tables earned their place by being written whether or not they render.
/// Asked where the money went, a model lays the tags out in a grid, and
/// shown as plain text that is a wall of pipes and dashes — the one shape
/// in an answer that is *less* readable unformatted than prose would have
/// been. See [answerBlocks].
///
/// Streaming is why the parser is forgiving: text arrives a few characters
/// at a time, so `**Rs 1,6` is a normal intermediate state. An unclosed
/// marker styles the rest of the text rather than printing the asterisks,
/// which keeps the line from flickering as the closing pair arrives.
library;

import 'package:flutter/material.dart';

/// A run of text and how it should look.
class AnswerSpan {
  const AnswerSpan(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.code = false,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool code;

  @override
  String toString() =>
      'AnswerSpan("$text"${bold ? ' bold' : ''}${italic ? ' italic' : ''}'
      '${code ? ' code' : ''})';

  @override
  bool operator ==(Object other) =>
      other is AnswerSpan &&
      other.text == text &&
      other.bold == bold &&
      other.italic == italic &&
      other.code == code;

  @override
  int get hashCode => Object.hash(text, bold, italic, code);
}

/// What kind of line this is.
enum AnswerLineKind { paragraph, bullet, numbered }

class AnswerLine {
  const AnswerLine(
    this.spans, {
    this.kind = AnswerLineKind.paragraph,
    this.marker,
  });

  final List<AnswerSpan> spans;
  final AnswerLineKind kind;

  /// For a numbered line, the number the model used — kept rather than
  /// recounted, because a model that writes 1, 2, 2 meant something.
  final String? marker;

  bool get isBlank =>
      kind == AnswerLineKind.paragraph &&
      spans.every((span) => span.text.trim().isEmpty);
}

/// Splits one line into styled runs.
///
/// Rules, in the order they are tried at each character: a backtick opens
/// code and runs to the next backtick, inside which nothing else is
/// markup; `**` toggles bold; a single `*` or `_` toggles italic, but only
/// where it is doing a marker's job — `_` inside a word is a name, and a
/// `*` with a space after it is a bullet somebody failed to put on its own
/// line.
List<AnswerSpan> answerSpans(String line) {
  final spans = <AnswerSpan>[];
  final buffer = StringBuffer();
  var bold = false;
  var italic = false;

  void flush({bool asCode = false}) {
    if (buffer.isEmpty) return;
    spans.add(
      AnswerSpan(
        buffer.toString(),
        bold: !asCode && bold,
        italic: !asCode && italic,
        code: asCode,
      ),
    );
    buffer.clear();
  }

  var i = 0;
  while (i < line.length) {
    final char = line[i];
    final next = i + 1 < line.length ? line[i + 1] : '';

    if (char == '`') {
      flush();
      final close = line.indexOf('`', i + 1);
      // An unclosed backtick while streaming: the rest is code so far.
      final end = close == -1 ? line.length : close;
      buffer.write(line.substring(i + 1, end));
      flush(asCode: true);
      i = close == -1 ? line.length : close + 1;
      continue;
    }

    if (char == '*' && next == '*') {
      flush();
      bold = !bold;
      i += 2;
      continue;
    }

    if ((char == '*' || char == '_') && _isMarker(line, i)) {
      flush();
      italic = !italic;
      i += 1;
      continue;
    }

    buffer.write(char);
    i += 1;
  }

  flush();
  return spans;
}

/// Whether a lone `*` or `_` at [index] is markup rather than a character
/// the sentence needed.
bool _isMarker(String line, int index) {
  final before = index == 0 ? '' : line[index - 1];
  final after = index + 1 < line.length ? line[index + 1] : '';

  // snake_case, file_names, tag_food: underscores between word characters
  // are part of the word.
  if (line[index] == '_') {
    final wordBefore = RegExp(r'\w').hasMatch(before);
    final wordAfter = RegExp(r'\w').hasMatch(after);
    if (wordBefore && wordAfter) return false;
  }

  // "* " at the start of a line is a bullet, not an italic.
  if (index == 0 && after == ' ') return false;

  // A marker opening a run is followed by something; one closing a run
  // follows something.
  return after != ' ' || before.isNotEmpty && before != ' ';
}

/// Splits an answer into lines, each knowing whether it is a list item.
List<AnswerLine> answerLines(String text) {
  final lines = <AnswerLine>[];

  for (final raw in text.split('\n')) {
    final line = raw.trimRight();
    final trimmed = line.trimLeft();

    final bullet = RegExp(r'^[-*•]\s+').firstMatch(trimmed);
    if (bullet != null) {
      lines.add(
        AnswerLine(
          answerSpans(trimmed.substring(bullet.end)),
          kind: AnswerLineKind.bullet,
        ),
      );
      continue;
    }

    final numbered = RegExp(r'^(\d{1,2})[.)]\s+').firstMatch(trimmed);
    if (numbered != null) {
      lines.add(
        AnswerLine(
          answerSpans(trimmed.substring(numbered.end)),
          kind: AnswerLineKind.numbered,
          marker: numbered.group(1),
        ),
      );
      continue;
    }

    // A heading is read as a bold line: the subset has no heading sizes,
    // and an answer in a chat bubble does not want them.
    final heading = RegExp(r'^#{1,6}\s+').firstMatch(trimmed);
    if (heading != null) {
      lines.add(
        AnswerLine([
          for (final span in answerSpans(trimmed.substring(heading.end)))
            AnswerSpan(
              span.text,
              bold: true,
              italic: span.italic,
              code: span.code,
            ),
        ]),
      );
      continue;
    }

    lines.add(AnswerLine(answerSpans(line)));
  }

  return lines;
}

/// One row of a table, already split into cells.
typedef AnswerRow = List<List<AnswerSpan>>;

/// A run of lines that belong together.
///
/// Everything is a [AnswerLineBlock] except a table, which cannot be a line
/// at a time: a grid only makes sense once its rows are read together, and
/// the column widths come from all of them.
sealed class AnswerBlock {
  const AnswerBlock();
}

class AnswerLineBlock extends AnswerBlock {
  const AnswerLineBlock(this.line);

  final AnswerLine line;
}

class AnswerTableBlock extends AnswerBlock {
  const AnswerTableBlock({required this.rows, required this.hasHeader});

  /// Body rows, with the header first when [hasHeader].
  final List<AnswerRow> rows;

  /// Whether the first row is a header. A table arriving a line at a time
  /// has no header until its `|---|---|` rule shows up.
  final bool hasHeader;

  int get columns =>
      rows.fold(0, (widest, row) => row.length > widest ? row.length : widest);
}

/// Whether [line] looks like a row of a pipe table.
///
/// A leading pipe is the whole test. Requiring a trailing one as well would
/// drop every row mid-stream, which is most of them while an answer is
/// still arriving.
bool isTableRow(String line) => line.trimLeft().startsWith('|');

/// Whether [line] is the `|---|:--:|` rule under a header.
bool isTableRule(String line) {
  final trimmed = line.trim();
  if (!trimmed.startsWith('|')) return false;
  return RegExp(r'^\|[\s:|-]+$').hasMatch(trimmed) && trimmed.contains('-');
}

/// Splits one `| a | b |` row into its cells.
///
/// The outer pipes are fences rather than separators, so the empty strings
/// they produce at either end are dropped — but only those, since a cell
/// genuinely left blank in the middle is a cell.
List<String> tableCells(String line) {
  var text = line.trim();
  if (text.startsWith('|')) text = text.substring(1);
  if (text.endsWith('|')) text = text.substring(0, text.length - 1);
  return [for (final cell in text.split('|')) cell.trim()];
}

/// Groups [answerLines] into blocks, gathering table rows as they run.
List<AnswerBlock> answerBlocks(String text) {
  final blocks = <AnswerBlock>[];
  final raw = text.split('\n');

  var i = 0;
  while (i < raw.length) {
    if (!isTableRow(raw[i])) {
      blocks.add(AnswerLineBlock(answerLines(raw[i]).single));
      i += 1;
      continue;
    }

    final consumed = <String>[];
    final rows = <AnswerRow>[];
    var hasHeader = false;
    while (i < raw.length && isTableRow(raw[i])) {
      consumed.add(raw[i]);
      if (isTableRule(raw[i])) {
        // The rule is not a row; it says the row above it was a header.
        hasHeader = rows.isNotEmpty;
        i += 1;
        continue;
      }
      rows.add([for (final cell in tableCells(raw[i])) answerSpans(cell)]);
      i += 1;
    }

    // Not a grid yet: a lone `|`, or one row with a single cell, which is
    // what the first frames of a table arriving look like. Left as the
    // text it is, it becomes a table on a later frame.
    if (rows.isEmpty || (rows.length == 1 && rows.single.length < 2)) {
      for (final line in consumed) {
        blocks.add(AnswerLineBlock(AnswerLine(answerSpans(line.trimRight()))));
      }
      continue;
    }

    blocks.add(AnswerTableBlock(rows: rows, hasHeader: hasHeader));
  }

  return blocks;
}

/// An answer, formatted.
class AnswerText extends StatelessWidget {
  const AnswerText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = style ?? theme.textTheme.bodyMedium ?? const TextStyle();
    final blocks = answerBlocks(text);

    TextSpan spanFor(AnswerSpan span) => TextSpan(
      text: span.text,
      style: span.code
          ? base.copyWith(
              fontFamily: 'monospace',
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            )
          : base.copyWith(
              fontWeight: span.bold ? FontWeight.w700 : base.fontWeight,
              fontStyle: span.italic ? FontStyle.italic : base.fontStyle,
            ),
    );

    Widget richText(List<AnswerSpan> spans, {TextStyle? override}) => Text.rich(
      TextSpan(
        children: [
          for (final span in spans)
            if (override == null)
              spanFor(span)
            else
              TextSpan(text: span.text, style: override),
        ],
      ),
    );

    Widget lineWidget(AnswerLine line) {
      if (line.isBlank) return const SizedBox(height: 8);
      if (line.kind == AnswerLineKind.paragraph) return richText(line.spans);

      return Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 22,
              child: Text(
                line.kind == AnswerLineKind.bullet ? '•' : '${line.marker}.',
                style: base,
              ),
            ),
            Expanded(child: richText(line.spans)),
          ],
        ),
      );
    }

    /// A grid, sized to its content and scrolled sideways if it does not
    /// fit.
    ///
    /// Horizontal scroll rather than wrapping every cell: these tables are
    /// money against a label, and a column of figures that wraps mid-number
    /// stops being a column. A table that fits — which is most of them, at
    /// three short columns — does not scroll at all.
    Widget tableWidget(AnswerTableBlock table) {
      final scheme = theme.colorScheme;
      final columns = table.columns;
      final rule = BorderSide(
        color: scheme.outlineVariant.withValues(alpha: 0.6),
      );
      final headerStyle = base.copyWith(
        fontWeight: FontWeight.w700,
        color: scheme.onSurfaceVariant,
      );

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: TableBorder(
              horizontalInside: rule,
              top: table.hasHeader ? BorderSide.none : rule,
              bottom: rule,
            ),
            children: [
              for (var r = 0; r < table.rows.length; r++)
                TableRow(
                  decoration: table.hasHeader && r == 0
                      ? BoxDecoration(
                          border: Border(bottom: rule.copyWith(width: 1.4)),
                        )
                      : null,
                  children: [
                    // Every row is padded out to the widest, because a
                    // Table demands square rows and a model writing one
                    // short row should not take the answer down with it.
                    for (var c = 0; c < columns; c++)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 6, 16, 6),
                        child: c < table.rows[r].length
                            ? richText(
                                table.rows[r][c],
                                override: table.hasHeader && r == 0
                                    ? headerStyle
                                    : null,
                              )
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final block in blocks)
          switch (block) {
            AnswerLineBlock(:final line) => lineWidget(line),
            AnswerTableBlock() => tableWidget(block),
          },
      ],
    );
  }
}
