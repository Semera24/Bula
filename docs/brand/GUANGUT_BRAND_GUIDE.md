# Guangut Software brand guide (for apps and AI agents)

Version 1 · 2026-12-20 · Owner: Yonas Sayfu, Guangut Software.
First used in Bula (decision D-30). Give this whole file to any agent that builds or restyles a Guangut Software app. Every value here was checked in Bula: contrast ratios are measured (WCAG 2.x), not estimated.

---

## 1. Instructions for an agent (copy this block into the prompt)

> Use the Guangut Software brand:
> - Colours: shiny blue `#0B5FA5` (primary), deep blue `#0A4F8F`, button blue `#1273BF`, bright blue `#1AA3E0` (decoration only, never behind text), yellow `#FFC20E` (highlights, selected item, badges), white `#FFFFFF` (cards) and `#F4F8FC` (page background), ink `#0E2238` (text), muted `#5A6B7D` (secondary text). Red `#D9433B` means error or alert only. Green `#1E8E5A` means success.
> - The "shine": a gradient from `#0A4F8F` through `#0B5FA5` to `#1273BF`, top-left to bottom-right, for headers, side bars and welcome screens. Only the app icon tile may end at `#1AA3E0`.
> - Text on blue is white. Yellow text on blue only at 18.7 px+ bold (or 24 px+ regular), never small. Never yellow text on white: use `#8A6100` for yellow-toned text on white.
> - Selected navigation item: yellow `#FFC20E` pill with ink `#0E2238` icon and label.
> - Primary buttons: blue `#0B5FA5` with white text. One highlighted call to action per screen may be yellow with ink text.
> - Ethiopic text: font fallback `Noto Sans Ethiopic, Nyala, Ebrima, Abyssinica SIL`.
> - Credit line: "Developed by Yonas Sayfu · Guangut Software", with the contact address from section 7, on an About page.
> - Phone: a bottom bar holds the role's 2–4 main screens plus "More", and More (or ☰) opens a menu with the rest. Tablet (≥ 600 dp wide): a collapsible blue sidebar.
> - Check contrast (4.5:1 for normal text, 3:1 for large text and icons) before finishing.

---

## 2. Colour palette

| Token | Hex | RGB | Use | Never |
|---|---|---|---|---|
| `brand` (shiny blue) | `#0B5FA5` | 11, 95, 165 | primary buttons, app bar accents, links, selection, chart bars | — |
| `brandDeep` | `#0A4F8F` | 10, 79, 143 | start of the shine gradient, pressed states | — |
| `brandButton` | `#1273BF` | 18, 115, 191 | end of the shine gradient, secondary filled buttons | — |
| `brandSoft` | `#3E8ED0` | 62, 142, 208 | chart bars, soft icons | small text on white |
| `brandBright` | `#1AA3E0` | 26, 163, 224 | app-icon tile shine, tab indicators, decoration | behind or as text |
| `accent` (Guangut yellow) | `#FFC20E` | 255, 194, 14 | selected nav item, highlight bar, badges, one hero call to action | as text on white or small text on blue |
| `accentInk` | `#8A6100` | 138, 97, 0 | yellow-toned text on white (warnings, "pending") | — |
| `white` | `#FFFFFF` | 255, 255, 255 | cards, sheets, bottom bar, text on blue | — |
| `canvas` | `#F4F8FC` | 244, 248, 252 | page background | — |
| `tint` | `#E4EFFA` | 228, 239, 250 | icon wells, selected list rows, light tiles on blue | — |
| `ink` | `#0E2238` | 14, 34, 56 | body text, text on yellow | — |
| `muted` | `#5A6B7D` | 90, 107, 125 | secondary text, inactive icons | — |
| `alert` | `#D9433B` | 217, 67, 59 | errors, late orders, destructive actions | decoration or brand accents |
| `success` | `#1E8E5A` | 30, 142, 90 | success, "online", paid | — |
| `info` (logo blue) | `#0099C8` | 0, 153, 204 | info states, ጓንጉት lettering | small text on white (3.3:1) |
| `darkBg` | `#0B1826` | 11, 24, 38 | dark screens (kitchen display) | — |
| `darkCard` | `#15263A` | 21, 38, 58 | cards on dark screens | — |

### Measured contrast

| Foreground on background | Ratio | OK for |
|---|---|---|
| white on `#0A4F8F` | 8.31 | all text |
| white on `#0B5FA5` | 6.57 | all text |
| white on `#1273BF` | 4.96 | all text |
| white on `#1AA3E0` | 2.85 | **nothing text**: decoration only |
| ink `#0E2238` on yellow `#FFC20E` | 9.95 | all text |
| yellow `#FFC20E` on `#0A4F8F` | 5.13 | all text, on the deep end only |
| yellow `#FFC20E` on `#0B5FA5` | 4.06 | large or bold-large text only |
| yellow `#FFC20E` on white | 1.62 | **never** |
| `#8A6100` on white | 5.54 | all text |
| ink on `#F4F8FC` | 15.08 | all text |
| `#0B5FA5` on `#F4F8FC` | 6.16 | all text, links |
| muted `#5A6B7D` on white | 5.48 | all text |
| alert `#D9433B` on white | 4.36 | large text, icons, borders; pair small text with an icon |
| success `#1E8E5A` on white | 4.14 | large text, icons, pills |
| `#0099C8` on white | 3.29 | large text and icons only |

---

## 3. The "shine" gradient

```
linear-gradient(135deg, #0A4F8F 0%, #0B5FA5 55%, #1273BF 100%)
```

Use it for headers, sidebars, drawers, welcome screens and hero cards. White text is safe on every stop.

The **app icon tile only** (no text on it) may end brighter:

```
linear-gradient(135deg, #0A4F8F 0%, #0B5FA5 55%, #1AA3E0 100%)
```

---

## 4. Code you can paste

### Flutter (Material 3)

```dart
import 'package:flutter/material.dart';

abstract final class GuangutColors {
  static const brand = Color(0xFF0B5FA5);
  static const brandDeep = Color(0xFF0A4F8F);
  static const brandButton = Color(0xFF1273BF);
  static const brandSoft = Color(0xFF3E8ED0);
  static const brandBright = Color(0xFF1AA3E0); // decoration only
  static const accent = Color(0xFFFFC20E); // never text on white
  static const accentInk = Color(0xFF8A6100);
  static const canvas = Color(0xFFF4F8FC);
  static const tint = Color(0xFFE4EFFA);
  static const ink = Color(0xFF0E2238);
  static const muted = Color(0xFF5A6B7D);
  static const alert = Color(0xFFD9433B);
  static const success = Color(0xFF1E8E5A);
  static const info = Color(0xFF0099C8);
  static const darkBg = Color(0xFF0B1826);
  static const darkCard = Color(0xFF15263A);

  /// Headers, sidebars, welcome screens: white text is safe on all of it.
  static const shine = LinearGradient(
    colors: [brandDeep, brand, brandButton],
    stops: [0, 0.55, 1],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// App icon tile only (no text on it).
  static const iconShine = LinearGradient(
    colors: [brandDeep, brand, brandBright],
    stops: [0, 0.55, 1],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

const ethiopicFallback = ['Noto Sans Ethiopic', 'Nyala', 'Ebrima', 'Abyssinica SIL'];

ThemeData guangutTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: GuangutColors.brand,
    primary: GuangutColors.brand,
    secondary: GuangutColors.brandButton,
    tertiary: GuangutColors.accent,
    error: GuangutColors.alert,
    surface: Colors.white,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: GuangutColors.canvas,
    textTheme: base.textTheme.apply(
      bodyColor: GuangutColors.ink,
      displayColor: GuangutColors.ink,
      fontFamilyFallback: ethiopicFallback,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: GuangutColors.brand,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: GuangutColors.accent,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? GuangutColors.ink
                : GuangutColors.muted,
          )),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: GuangutColors.ink,
    ),
  );
}
```

### CSS (web apps)

```css
:root {
  --gg-brand: #0B5FA5;
  --gg-brand-deep: #0A4F8F;
  --gg-brand-button: #1273BF;
  --gg-brand-soft: #3E8ED0;
  --gg-brand-bright: #1AA3E0; /* decoration only */
  --gg-accent: #FFC20E;       /* never text on white */
  --gg-accent-ink: #8A6100;
  --gg-white: #FFFFFF;
  --gg-canvas: #F4F8FC;
  --gg-tint: #E4EFFA;
  --gg-ink: #0E2238;
  --gg-muted: #5A6B7D;
  --gg-alert: #D9433B;
  --gg-success: #1E8E5A;
  --gg-info: #0099C8;
  --gg-dark-bg: #0B1826;
  --gg-dark-card: #15263A;
  --gg-shine: linear-gradient(135deg, #0A4F8F 0%, #0B5FA5 55%, #1273BF 100%);
  --gg-radius-card: 18px;
  --gg-radius-control: 14px;
  --gg-font: system-ui, "Segoe UI", Roboto, "Noto Sans Ethiopic", Nyala, Ebrima, sans-serif;
}
body { background: var(--gg-canvas); color: var(--gg-ink); font-family: var(--gg-font); }
.gg-header { background: var(--gg-shine); color: #fff; }
.gg-btn { background: var(--gg-brand); color: #fff; border-radius: var(--gg-radius-control); min-height: 48px; }
.gg-btn--hero { background: var(--gg-accent); color: var(--gg-ink); }
.gg-nav-item[aria-current="page"] { background: var(--gg-accent); color: var(--gg-ink); }
```

### Tailwind (`tailwind.config.js`)

```js
theme: { extend: { colors: { gg: {
  brand: '#0B5FA5', deep: '#0A4F8F', button: '#1273BF', soft: '#3E8ED0',
  bright: '#1AA3E0', accent: '#FFC20E', 'accent-ink': '#8A6100',
  canvas: '#F4F8FC', tint: '#E4EFFA', ink: '#0E2238', muted: '#5A6B7D',
  alert: '#D9433B', success: '#1E8E5A', info: '#0099C8',
}}}}
```

### Android resources (`res/values/colors.xml`)

```xml
<resources>
    <color name="gg_blue">#0B5FA5</color>
    <color name="gg_blue_deep">#0A4F8F</color>
    <color name="gg_blue_bright">#1AA3E0</color>
    <color name="gg_yellow">#FFC20E</color>
    <color name="gg_white">#F4F8FC</color>
</resources>
```

For the adaptive launcher icon background (`res/drawable/ic_launcher_bg.xml`):

```xml
<shape xmlns:android="http://schemas.android.com/apk/res/android">
    <gradient android:angle="315" android:type="linear"
        android:startColor="@color/gg_blue_deep"
        android:centerColor="@color/gg_blue"
        android:endColor="@color/gg_blue_bright" />
</shape>
```

Splash screen: solid `#0B5FA5`, with the app's mark centred. Web `manifest.json`: `"theme_color": "#0B5FA5"`, `"background_color": "#0B5FA5"`.

---

## 5. Shape, type and spacing (as in Bula)

- Corners: cards 18, buttons and inputs 14, chips and pills fully round, icon tiles 26 % of their size.
- Buttons: at least 48 × 48 dp (52 high in Bula). Touch targets are never smaller.
- Cards: white, no shadow, 1 px border `rgba(0,0,0,0.08)`.
- Type: the platform font (Roboto on Android, Segoe UI on Windows) with the Ethiopic fallback list. Titles weigh 700–800, body 400–500. Amharic needs about 10 % more line height than English.
- Spacing: 4-point grid; screen padding 20 on phones, 28 on tablets.
- Breakpoints: phone < 600 dp, tablet 600–899, wide ≥ 900. Lay out by the width actually available (minus any sidebar), not the window width.

---

## 6. Navigation pattern

| Device | Main screens | Everything else |
|---|---|---|
| Phone (< 600 dp) | Bottom bar: 2–4 of the role's daily screens + **More** | More, or ☰ in the header, opens a drawer: the other screens, then language, About, switch user, sign out; credit line at the foot |
| Tablet (≥ 600 dp) | Blue sidebar (shine): main screens at the top | Same list below a divider; a ☰ toggle collapses it to icons (264 → 76 dp) and the choice is kept |

- Selected item: yellow pill, ink icon and label. Others: muted grey (bottom bar) or white (sidebar).
- Main screens replace each other (no back stack). Screens with their own layout open on top, so Back returns.
- Menus list only what the signed-in role may open.

---

## 7. Logo, credit and contact

- **Logo file:** `apps/prototype/brand/guangut_logo.svg` in the Bula repository. It is converted from the owner's `Guangut Only Color.ai` and shows ten stars, the arc and the word ጓንጉት. Copy this SVG into other apps; don't redraw the logo.
- Colours inside the logo file are kept as the owner made them: lettering `#0099C8`, stars `#E4E65C` with `#4CB648` outline, arc `#C0272D`. Don't recolour the logo to the UI palette.
- Subtitle under the word mark: "Guangut Software". Bula sets it as text in blue `#0B5FA5`, monospace-style, as on the company's mockups.
- Clear space: at least the height of one star on every side. Smallest width: 160 px on screens.
- On blue or dark backgrounds, put the logo on a white card. Don't place it straight on the gradient.
- **Credit (About page):** "Developed by Yonas Sayfu", "Company: Guangut Software (ጓንጉት ሶፍትዌር)", "Contact: guanguttechplush@gmail.com", "© 2026 Guangut Software".
  - ⚠ Confirm the contact address before release. The owner typed `guanguttechplush@gmail.com` ("plush"); check that this spelling is intended.
- The product mark (for example Bula's bowl) sits on the shine tile and is different from the company logo. Each app keeps its own product mark and uses the company logo only on About and splash credits.

---

## 8. Don'ts

- No yellow text on white; no small yellow text on blue.
- No text on the bright blue `#1AA3E0`.
- No red for decoration or "brand energy": red means something is wrong.
- Don't show colour alone for a state: add a word or an icon (late, paid, offline).
- Don't put brown, coffee or other old palettes back. D-30 replaced them in Bula.
- Don't stretch, recolour or redraw the Guangut logo.

---

## 9. Where this comes from in Bula

| What | File |
|---|---|
| Palette and theme | `apps/prototype/lib/app/theme.dart` (`BulaColors`, `bulaTheme()`) |
| Navigation frame | `apps/prototype/lib/widgets/staff_shell.dart` |
| Welcome, register, join, About | `apps/prototype/lib/screens/welcome_screen.dart`, `register_screen.dart`, `about_screen.dart` |
| Credit and contact constants | `apps/prototype/lib/app/about_info.dart` |
| Logo SVG and painter generator | `apps/prototype/brand/guangut_logo.svg`, `tools/prototype/gen_guangut_logo.py` |
| Android colours and icon | `apps/prototype/android/app/src/main/res/values/colors.xml`, `drawable/ic_launcher_bg.xml` |
| Icon renderer | `tools/prototype/render_icons.mjs` |
| Decision | `docs/07_DECISIONS_AND_SOURCES.md`, D-30 |
