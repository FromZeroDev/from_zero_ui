# fz_state_positioning

Utilities for measuring and tracking widget positions, sizes, and layout changes in Flutter. Provides mixins for State classes, notifier-based controllers, and a `RememberMaxSize` widget.

## Usage

```dart
import 'package:fz_state_positioning/fz_state_positioning.dart';

class MyWidget extends StatefulWidget {
  @override
  State<MyWidget> createState() => _MyWidgetState();
}

class _MyWidgetState extends State<MyWidget> with StatePositioningMixin {
  @override
  Widget build(BuildContext context) {
    final positioning = getPositioning();
    return Container();
  }
}
```

## RememberMaxSize

Wraps a child and remembers the largest size it has laid out at, so frequent
child size changes do not affect the parent layout.

Set `resetOnConstraintsChange: true` when the parent can lay the widget out with
different constraints, for example while a bar animates to another screen edge.
The remembered size is then discarded whenever the constraints change, so a
temporarily large size can't be kept forever.
