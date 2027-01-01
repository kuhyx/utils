import 'dart:math' as math;

import 'package:design_system/src/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A grid of square cells that always fits its box, so it never scrolls
/// vertically.
///
/// Rows per page come from the height the parent gives it; the overflow moves
/// to further pages in a horizontal [PageView], marked by dots once there is
/// more than one (a "n / N" counter past 12 pages). [itemBuilder] gets the
/// global item index and must fill the cell it is given: a square of up to
/// column width plus [labelHeight], the rows stretching to use up the
/// leftover height.
class FitGrid extends StatefulWidget {
  /// Creates the grid.
  const FitGrid({
    required this.itemCount,
    required this.itemBuilder,
    this.columns,
    this.labelHeight = 0,
    this.minSquare = 1,
    this.spacing = AppSpacing.sm,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.md),
    super.key,
  });

  /// Number of items across all pages.
  final int itemCount;

  /// Builds item `index`, counted over all pages.
  final IndexedWidgetBuilder itemBuilder;

  /// Cells per row. Null: 3, and more in a wide box, so that no cell is wider
  /// than [maxCell].
  final int? columns;

  /// Widest cell when [columns] is null. Three cells across a 4K window are
  /// 1260 px wide each, and a browser without WebGL (LibreWolf) takes up to a
  /// second to draw one again under the mouse.
  static const maxCell = 280.0;

  /// Height reserved under each square, for a caption.
  final double labelHeight;

  /// Least square side, as a fraction of the column width. Below 1 the
  /// builder may be given a cell too short for a full-width square, and must
  /// shrink its square to the cell height minus [labelHeight].
  final double minSquare;

  /// Gap between cells, both ways.
  final double spacing;

  /// Space around the cells.
  final EdgeInsets padding;

  @override
  State<FitGrid> createState() => _FitGridState();
}

const double _dotSize = AppSpacing.sm;
const double _dotsHeight = AppSpacing.md + AppSpacing.xs;

// Above this many pages a row of dots outgrows a phone width, so the
// indicator becomes a "n / N" counter instead.
const int _maxDots = 12;

class _FitGridState extends State<FitGrid> {
  final _controller = PageController();
  var _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int _rowsFor(double height, double cellHeight) => math.max(
    1,
    ((height + widget.spacing) / (cellHeight + widget.spacing)).floor(),
  );

  int _pagesFor(int perPage) =>
      math.max(1, (widget.itemCount / perPage).ceil());

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = widget;
      // The counter under the grid grows with the text size.
      final dotsHeight = MediaQuery.textScalerOf(context).scale(_dotsHeight);
      final inner = box.maxWidth - w.padding.horizontal;
      final columns =
          w.columns ??
          math.max(
            3,
            ((inner + w.spacing) / (FitGrid.maxCell + w.spacing)).ceil(),
          );
      final cellW = (inner - w.spacing * (columns - 1)) / columns;
      final height = box.maxHeight - w.padding.vertical;
      final minCellH = cellW * w.minSquare + w.labelHeight;
      var rows = _rowsFor(height, minCellH);
      final pages = _pagesFor(rows * columns);
      if (pages > 1) {
        rows = _rowsFor(height - dotsHeight, minCellH);
      }
      final perPage = rows * columns;
      final count = _pagesFor(perPage);
      final pageHeight = height - (count > 1 ? dotsHeight : 0);
      final cellH = math.max(
        minCellH,
        (pageHeight + w.spacing) / rows - w.spacing,
      );
      return Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: count,
              onPageChanged: (p) => setState(() => _page = p),
              itemBuilder: (context, p) => Padding(
                padding: w.padding,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: _pageOf(
                    context,
                    first: p * perPage,
                    rows: rows,
                    columns: columns,
                    cell: Size(cellW, cellH),
                  ),
                ),
              ),
            ),
          ),
          if (count > 1)
            _Dots(count: count, current: math.min(_page, count - 1)),
        ],
      );
    },
  );

  Widget _pageOf(
    BuildContext context, {
    required int first,
    required int rows,
    required int columns,
    required Size cell,
  }) {
    final w = widget;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows; r++) ...[
          if (r > 0) SizedBox(height: w.spacing),
          Row(
            children: [
              for (var c = 0; c < columns; c++) ...[
                if (c > 0) SizedBox(width: w.spacing),
                SizedBox.fromSize(
                  size: cell,
                  child: first + r * columns + c < w.itemCount
                      // Its own context: the page's is not built again when
                      // the theme turns dark, and the cell kept its colours.
                      ? Builder(
                          builder: (context) =>
                              w.itemBuilder(context, first + r * columns + c),
                        )
                      : null,
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        height: MediaQuery.textScalerOf(context).scale(_dotsHeight),
        child: count > _maxDots
            ? Center(
                child: Text(
                  '${current + 1} / $count',
                  key: const ValueKey<String>('fit-grid-page-counter'),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < count; i++)
                    Container(
                      key: ValueKey<String>('fit-grid-dot-$i'),
                      width: _dotSize,
                      height: _dotSize,
                      margin: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == current
                            ? scheme.primary
                            : scheme.outlineVariant,
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
