/// Landscape: the picture on one side, everything to read or touch on the other. Nothing is
/// drawn over the picture, and the panel stays wide enough to be read from 3 m.
library;

import 'package:material_ui/material_ui.dart';

bool isLandscape(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width > size.height;
}

/// A phone held in landscape (never a tablet): no height to spare for title bars.
bool isShort(BuildContext context) =>
    isLandscape(context) && MediaQuery.sizeOf(context).height < 500;

/// 40 % of the width: a 4:3 picture fills the rest on every iPhone.
double sidePanelWidth(double width) => (width * 0.4).clamp(260.0, 400.0);

class SplitView extends StatelessWidget {
  const SplitView({
    super.key,
    required this.picture,
    required this.panel,
    this.panelOnLeft = false,
  });

  final Widget picture, panel;
  final bool panelOnLeft;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = SizedBox(width: sidePanelWidth(box.maxWidth), child: panel);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (panelOnLeft) side,
          Expanded(child: picture),
          if (!panelOnLeft) side,
        ],
      );
    },
  );
}
