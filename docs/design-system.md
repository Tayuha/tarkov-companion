# Phosphor design system

The client uses a single visual direction: **phosphor green**. It is a dense,
quiet, local-first interface built from green-black surfaces, pale-green text and
a mint accent reserved for decisions and confirmed progress. The full visual
reference is [`design/README.md`](../design/README.md) and the previews in
`design/preview/`.

This document covers the shared Flutter layer added in T8.12. It is token,
theme and primitive code plus the component gallery. T8.13 installed
`buildAppTheme()` in `app/lib/main.dart` and migrated the Items catalog and
item detail; T8.14 migrated the Quest list and quest detail. Every feature
screen now reads the same tokens and primitives. The component gallery and the
theme tests remain the proof of the system.

## Where it lives

| File | Purpose |
|---|---|
| `app/packages/features/lib/src/theme/app_tokens.dart` | `AppTokens` — the only file with colour literals. |
| `app/packages/features/lib/src/theme/app_theme.dart` | `buildAppTheme()` — dark `ThemeData`, `ColorScheme`, typography and component themes. |
| `app/packages/features/lib/src/theme/app_primitives.dart` | Panels, labels, buttons, chips, status badges, stat tiles, progress bars and the sample data row. |
| `app/packages/features/lib/src/theme/theme.dart` | Barrel export, re-exported from `tarkov_companion_features.dart`. |
| `app/packages/features/test/theme/` | Contrast, theme and primitive tests plus the 1x component golden. |

## Colour tokens

| Token | Hex | Use |
|---|---|---|
| `background` | `#070D08` | Page and table background |
| `surface` | `#0D1510` | Cards and panels |
| `surfaceRaised` | `#121C15` | Inputs and raised cells |
| `surfaceHigh` | `#18251B` | Highest resting surface |
| `border` | `#223529` | Structural rules and outlines |
| `borderSoft` | `#1B2A20` | Quiet separators |
| `text` | `#DCF3E2` | Primary text |
| `muted` | `#8FA894` | Secondary text and labels |
| `dim` | `#5F7A66` | Disabled and decorative text |
| `accent` | `#7DF7A8` | Decision, selection, confirmed progress |
| `accentDeep` | `#17452A` | Selected fill behind the accent |
| `success` | `#5FBF7A` | Available and successful states |
| `danger` | `#D27A6A` | Failed states and negative change |
| `info` | `#7DDCC4` | In-progress states and links |
| `value` | `#C9D99A` | Prices, standing, numeric values |
| `onAccent` | `#04140A` | Text drawn on the accent fill |
| `focusRing` | `#7DF7A8` | The 2 px keyboard focus ring (`focusRingWidth`) |

The focus ring reuses the accent so keyboard focus and selection read as the
same decision colour. It is painted at `focusRingWidth` (2 logical pixels) as an
overlay, never as layout padding: a focused control does not move or change
size. Inputs use the same two-pixel accent `focusedBorder` from the input
decoration theme, and `ThemeData.focusColor` carries a quiet accent tint for
InkWell controls that are not wrapped by `AppFocusRing`.

Contrast, measured with the WCAG 2.x relative-luminance formula:

| Pair | Ratio |
|---|---|
| `text` / `surface` | 15.87 |
| `text` / `background` | 16.78 |
| `accent` / `background` | 14.71 |
| `onAccent` / `accent` | 14.19 |
| `muted` / `surface` | 7.24 |
| `success` / `surface` | 8.15 |
| `danger` / `surface` | 5.95 |
| `info` / `surface` | 11.40 |
| `value` / `surface` | 12.26 |

`dim` is 3.94 on `surface` and is intentionally limited to disabled or
non-essential text; it is not a body-text colour.

## Scales

**Spacing** — a strict 4 px grid: `4, 8, 12, 16, 24, 32, 48`
(`spaceXs` … `space3xl`).

**Radii** — `2` structural corners, `4` controls, and `999` for pills.

**Type** — Bender for UI, DejaVu Sans Mono for data. Bender has a larger
x-height and runs about 10% wider than the previous condensed display face, so
the display, heading and body sizes are pulled back and carry a small negative
tracking. The mono scale is unchanged, keeping the deliberate display/mono
pairing for stats and labels.

| Token | Size | Family | Weight | Tracking |
|---|---|---|---|---|
| `display` | 31 | Bender | 700 | -0.3 |
| `h1` | 20 | Bender | 700 | -0.2 |
| `h2` | 15 | Bender | 700 | -0.1 |
| `body` | 11.5 | Bender | 400 | -0.05 |
| `label` | 8 | DejaVu Sans Mono | 500, uppercase | 1.2 |
| `data` | 11 | DejaVu Sans Mono | 400 | 0 |

Bender ships Regular (400), Bold (700) and Black (900). The UI scale uses
Regular and Bold; Black is available for wordmark-scale display. If a glyph is
missing from Bender, Flutter falls back to the platform UI sans, and data that
must stay monospaced always uses DejaVu Sans Mono.

Numbers keep their sign or currency. Colour is never the only carrier of
meaning.

## Using the theme

Import the features barrel:

```dart
import 'package:tarkov_companion_features/tarkov_companion_features.dart';
```

Read the active tokens, or build the shared theme:

```dart
final tokens = AppTokens.of(context);
final theme = buildAppTheme();
```

`buildAppTheme()` returns the theme; the app installs it in `app/lib/main.dart`.
Tests and isolated screen previews opt in explicitly:

```dart
MaterialApp(
  theme: buildAppTheme(),
  home: const CatalogScreen(...),
);
```

Token access inside a primitive:

```dart
Container(
  padding: EdgeInsets.all(tokens.spaceLg),
  decoration: BoxDecoration(
    color: tokens.surface,
    border: Border.all(color: tokens.border),
    borderRadius: BorderRadius.circular(tokens.radiusSm),
  ),
);
```

Never write a colour literal outside `app_tokens.dart`. Derive hover, tint and
disabled colours from a token with `withValues(alpha: …)` or `Color.alphaBlend`.

## Primitives

| Widget | Use |
|---|---|
| `AppPanel` | A flat bordered surface with an optional uppercase label and trailing widget. |
| `AppSectionLabel` | An 8 px uppercase mono section or field label. |
| `AppButton` | Compact action with `primary`, `secondary`, `ghost` and `danger` variants. |
| `AppChip` | A pill filter chip, `selected` or neutral. |
| `AppStatusBadge` | `available`, `inProgress`, `completed`, `failed` and `locked` states. |
| `AppStatTile` | A label/value cell for inspector statistics. |
| `AppProgressBar` | A 3 px progress rail with optional label and readout. |
| `AppDataRow` | The compact name/meta/value/delta row used as the list density sample. |
| `AppFocusRing` | A non-traversing wrapper that paints the tokenised ring around any focused descendant; used by list rows, chips, buttons, dropdowns and pagination. |

### Focus

`AppFocusRing` (`lib/src/catalog/focus_ring.dart`) wraps a control without
adding a tab stop. It observes the focused `InkWell`, `DropdownButton`,
`IconButton` or `TextField` inside it and paints the accent ring as a
`Positioned.fill` overlay, so focus never shifts layout. List rows pass
`scrollIntoView: true`; gaining focus scrolls the row into the nearest
scrollable, which keeps Tab traversal usable in the virtualised list.

```dart
AppFocusRing(
  borderRadius: BorderRadius.circular(tokens.radiusSm),
  focusKey: const Key('catalog-row-focus'),
  ringKey: const Key('catalog-row-ring'),
  scrollIntoView: true,
  child: CatalogTableRow(item: item, onTap: open),
);
```

The ring is not a substitute for semantics. A control still needs its own
button semantics and an `onTap`; the wrapper only makes the focused state
visible. The screen-level `FocusSearchIntent` and `DismissListFocusIntent`
(bound to `/` and Escape) live in the same file so both lists share the
shortcut contract.

### Buttons

```dart
AppButton(
  label: 'Mark completed',
  variant: AppButtonVariant.secondary,
  onPressed: markCompleted,
);

AppButton(
  label: 'Mark in progress',
  onPressed: markInProgress,
);

AppButton(label: 'Delete', variant: AppButtonVariant.danger, onPressed: delete);
```

A null `onPressed` renders the disabled treatment. Use `expand: true` when the
button should fill the parent width.

### Chips and states

```dart
const AppChip(label: 'Flea eligible', selected: true);
const AppChip(label: 'Neutral');
const AppStatusBadge(status: AppStatus.inProgress);
```

### Panel, statistics and progress

```dart
AppPanel(
  label: 'Objective progress',
  trailing: Text('2 / 3', style: tokens.dataStyle),
  child: AppProgressBar(
    value: 2 / 3,
    label: 'Find the convoy',
    trailing: '2 / 3',
  ),
);

const AppStatTile(label: 'Recoil', value: '63 / 171');
```

### Sample data row

```dart
AppDataRow(
  name: 'Colt M4A1 5.56x45',
  meta: 'Assault rifle · 5.56x45',
  value: '114,728 ₽',
  delta: '+22.0%',
  deltaColor: tokens.success,
  selected: true,
);
```

The row is presentational. Screens wrap it in an `InkWell` or selection
handler when they migrate.

## Fonts and licences

The app bundles five faces under `app/assets/fonts/`:

| File | Family | Weight |
|---|---|---|
| `Bender-Regular.otf` | Bender | 400 |
| `Bender-Bold.otf` | Bender | 700 |
| `Bender-Black.otf` | Bender | 900 |
| `DejaVuSansMono.ttf` | DejaVu Sans Mono | 400 |
| `DejaVuSansMono-Bold.ttf` | DejaVu Sans Mono | 700 |

They are declared in `app/pubspec.yaml`. Licences ship beside the binaries:

- `app/assets/licenses/Bender-OFL.txt` — SIL Open Font License 1.1, the
  unmodified licence shipped with the Bender OFL distribution.
- `app/assets/licenses/DejaVu-LICENSE.txt` — Bitstream Vera / DejaVu licence,
  from `/usr/share/licenses/ttf-dejavu/LICENSE`.

Bender is by Jovanny Lemonad, distributed under the SIL Open Font License 1.1
(<https://scripts.sil.org/OFL>) from the free 1001fonts release. It is not the
commercial MyFonts listing. The OFL permits bundling and embedding; the
italic/light variants are intentionally not shipped. Both licences are
declared as app assets. Font files themselves are build inputs and are not
exposed as runtime assets.

## Tests and the golden

```bash
cd app
flutter test packages/features/test/theme
flutter test packages/features/test/theme --update-goldens
```

- `tokens_test.dart` checks the required WCAG AA pairs, the spacing/radius/type
  scales, `copyWith` and `lerp`.
- `focus_test.dart` checks the focus-ring token and that the input theme uses
  the same two-pixel accent border.
- `theme_test.dart` checks the dark `ColorScheme`, the token extension, both
  font families, and that Material's default primary is gone.
- `primitives_test.dart` smoke-tests every primitive and compares a **1x,
  880 × 660** component gallery on the phosphor background. The test loads the
  bundled fonts directly so the golden shows real type rather than Ahem boxes.

Regenerate the golden only on Linux and inspect the PNG before committing. The
gallery is intentionally small and flat so it remains stable across runs.

## Rules

- Density is the feature. Desktop rows stay near 72 px; touch rows near 84–86 px.
- Accent means a decision, a selection or confirmed progress. It is not
  decoration.
- No rounded glass, gloss or decorative gradients. Two-pixel corners at most.
- Every screen must stay legible offline and at 100% zoom.
- Item art remains a placeholder until licensing/branding is decided.
- Items migrated in T8.13; Quests migrated in T8.14.
