# Design System Package

This package contains the design system for the team collaboration workspace. It is built using the design skills (manual, non-AI):

- **vercel-labs/agent-skills@web-design-guidelines**
- **leonxlnx/taste-skill@design-taste-frontend**
- **uizze.sh@ui-taste**
- **nextlevelbuilder/ui-ux-pro-max-skill@design**

## Structure

```
packages/design-system/
├── README.md
├── lib/
│   └── theme.dart
└── pubspec.yaml
```

## Usage

```dart
import 'package:design_system/design_system.dart';

void main() {
  final theme = AppTheme.light;
  // Use theme for Flutter apps
}
```

## Flutter Integration

For Flutter apps, the design system can be used as:

```dart
import 'package:design_system/theme.dart';

ThemeData appTheme = lightTheme();
```

## Web Integration

For web apps, the design tokens can be used as CSS variables:

```css
:root {
  --primary-color: #007bff;
  --text-color: #333333;
}
```