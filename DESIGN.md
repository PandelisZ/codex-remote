---
name: Codex Remote
description: A wall of sleeping burgundy servers; press a cloud and one wakes up in cream with a green lamp.
colors:
  night: "#2a060e"
  wine: "#6d1426"
  berry: "#9b2236"
  cream: "#fbeeee"
  paper: "#ffffff"
  ink: "#2a0a12"
  soft: "#6b444c"
  rose: "#ecc9cd"
  line: "#e6cdd0"
  lamp: "#4fd07e"
typography:
  display:
    fontFamily: "Host Grotesk, Helvetica Neue, sans-serif"
    fontSize: "clamp(46px, 6.5vw, 96px)"
    fontWeight: 800
    lineHeight: 0.98
    letterSpacing: "-0.035em"
  headline:
    fontFamily: "Host Grotesk, Helvetica Neue, sans-serif"
    fontSize: "clamp(38px, 5.2vw, 76px)"
    fontWeight: 800
    lineHeight: 0.98
    letterSpacing: "-0.035em"
  title:
    fontFamily: "Host Grotesk, Helvetica Neue, sans-serif"
    fontSize: "23px"
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: "-0.015em"
  lead:
    fontFamily: "Host Grotesk, Helvetica Neue, sans-serif"
    fontSize: "clamp(19px, 1.6vw, 22px)"
    fontWeight: 400
    lineHeight: 1.45
  body:
    fontFamily: "Host Grotesk, Helvetica Neue, sans-serif"
    fontSize: "18px"
    fontWeight: 400
    lineHeight: 1.55
  command:
    fontFamily: "ui-monospace, SF Mono, Menlo, Consolas, monospace"
    fontSize: "16px"
    fontWeight: 400
rounded:
  button: "9px"
  command: "14px"
  panel: "16px"
  pill: "24px"
spacing:
  gap: "clamp(88px, 11vw, 168px)"
  gutter: "clamp(20px, 4vw, 48px)"
components:
  command-bar:
    backgroundColor: "{colors.ink}"
    textColor: "{colors.cream}"
    typography: "{typography.command}"
    rounded: "{rounded.command}"
    padding: "8px 8px 8px 20px"
  copy-button:
    backgroundColor: "{colors.lamp}"
    textColor: "{colors.ink}"
    rounded: "{rounded.button}"
    padding: "0 18px"
    height: "44px"
  copy-button-hover:
    backgroundColor: "#7fe3a3"
  cloud-button:
    backgroundColor: "#4a0d1b"
    textColor: "{colors.cream}"
    rounded: "{rounded.pill}"
    padding: "0 18px 0 14px"
    height: "48px"
  cloud-button-hover:
    backgroundColor: "{colors.berry}"
  cloud-button-made:
    backgroundColor: "{colors.cream}"
    textColor: "{colors.ink}"
  feature-panel:
    backgroundColor: "{colors.rose}"
    textColor: "{colors.ink}"
    rounded: "{rounded.panel}"
    padding: "clamp(24px, 5vw, 72px)"
---

# Design System: Codex Remote

This covers the website, `site/`. The macOS app follows Apple's guidelines and has its own rules in [docs/design.md](docs/design.md). Product facts are in [PRODUCT.md](PRODUCT.md); image sources are in [site/img/README.md](site/img/README.md).

## Overview

**Creative North Star: "The Sleeping Wall"**

The site is the app icon at full size: a wall of servers asleep in burgundy. Press a cloud and one slides out in cream, wearing that cloud's logo, and its lamp turns green. The visitor does the product's one click instead of reading a claim about it.

Everything after the wall is plain and large: big type, one idea per section, real app windows, and flat bands of colour taken from the icon.

**Key Characteristics:**
- A working 3D wall that responds to a press
- Burgundy, cream and lamp green, in whole bands
- One sans family, set very large and tight
- Real app captures with sample data
- Commands ready to copy

## Colors

Icon colours only. Whole sections change colour; small accents are rare.

### Primary
- **Night** (#2a060e): the hero behind the wall, the closing band, and command bars on Wine.
- **Wine** (#6d1426): the agents section.
- **Berry** (#9b2236): cloud logos on Paper, cloud-button hover, and the strongest permission step. The three steps run #7f1a2e, #8f2036, Berry.

### Secondary
- **Lamp** (#4fd07e): Copy buttons, text selection, focus rings on dark, and the whole changelog band. On the wall it means a machine is running.

### Neutral
- **Cream** (#fbeeee): the page background, and text on dark.
- **Paper** (#ffffff): the clouds section.
- **Ink** (#2a0a12): text on light and on Lamp; command bars.
- **Soft** (#6b444c): secondary text on Cream or Paper.
- **Rose** (#ecc9cd): the feature panel, and footer text on Night.
- **Line** (#e6cdd0): 1px dividers.

### Named Rules
**The Icon Palette Rule.** Interface colour comes from the icon. A cloud's brand colour appears only on its logo tile on a woken machine; everywhere else logos are one colour.

**The Ink on Lamp Rule.** Text on Lamp is always Ink, never Cream or white.

## Typography

**Display and Body Font:** Host Grotesk (with Helvetica Neue, sans-serif), weights 400, 500, 700 and 800.
**Command Font:** the system monospace stack.

### Hierarchy
- **Display** (800, clamp(46px, 6.5vw, 96px), 0.98): the page headline, held to 7.2em.
- **Headline** (800, clamp(38px, 5.2vw, 76px), 0.98): section headings. Headings inside panels and split rows step down; the changelog and closing headings go up to 96px.
- **Title** (700, 23px, 1.2): items within a section; 28px in the permission steps.
- **Lead** (400, clamp(19px, 1.6vw, 22px), 1.45): one short paragraph under a heading, at most 34em.
- **Body** (400, 18px, 1.55): everything else; 17px on phones. Supporting text is 16 to 17px.
- **Command** (16px; 14px on phones): copyable commands. Inline code is 0.88em.

### Named Rules
**The Mono Means Type It Rule.** Monospace is for commands, file names and tool names. Never use it for labels, headings or mood.

## Layout

Content sits in a 1280px column with fluid gutters. Sections are separated by one large gap (clamp(88px, 11vw, 168px)) and by band colour. Text and app windows share uneven two-column rows, and each row uses a different arrangement: split, panel, table, logo grid, two-column list.

The hero puts the words left, the woken machine right and the cloud buttons along the bottom.

- **1279px and below:** the machine moves under the words, and only one is out at a time. This number is also `COMPACT` in `site/js/wall.js`; change both together.
- **1160px:** commands wrap instead of scrolling.
- **900px:** rows become one column, logos two across, and table rows stack with their column names.
- **640px:** smaller type, full-width command bars, 44px cloud buttons.
- **370px:** more room above the machine buttons.

## Elevation & Depth

The page is flat. Depth belongs to the wall and to app windows.

### Shadow Vocabulary
- **App window** (`filter: drop-shadow(0 26px 34px rgb(42 6 14 / .26))`): real captures only. It follows the window's transparent corners.

### Named Rules
**The Real Depth Rule.** Panels, buttons and command bars have no shadow. Separate them with colour.

## Shapes

Soft rectangles, like the slabs. Radii grow with the object: Copy button 9px, command bar 14px, panel 16px, cloud button 24px (a full pill). The permission steps join into one block with only the outer corners rounded. Dividers are 1px Line; the older-versions list opens with a 2px Ink rule.

## Components

### The Wall
Hand-written WebGL2 in `site/js/wall.js`, with no library. Slabs sleep in burgundy. A pressed cloud's slab turns cream (0.7s) and slides out (1.3s); its lamp comes on (0.6s) only when the setup steps finish. All ease out to the fourth power. The view shifts slightly with the mouse, never with touch, and drawing stops when nothing moves or the wall is off screen.

The status line above the buttons names each step in words and says that nothing is really created. With Reduce Motion the machine appears finished, with no movement. Without WebGL or JavaScript the still `site/img/wall.webp` takes its place; without JavaScript the cloud buttons are hidden too. Dark gradients keep the headline readable.

### Command Bar
The main action. An Ink bar (Night on Wine) holding one real command and a Lamp Copy button, 44px tall. Hover lightens the button to #7fe3a3. It says "Copied" for 1.5 seconds and tells screen readers; if copying is blocked it selects the command and says "Selected". The download is a text link beneath, not a second button.

### Cloud Buttons
Pills with a one-colour 22px logo and the cloud's name, 48px tall. At rest #4a0d1b; hover turns Berry and rises 2px; once its machine is out, Cream with Ink text.

### App Windows
Captures of the real app with sample data, never redrawn in HTML. Each has full alt text and the App window shadow.

### Feature Panel
A Rose block with a 16px radius pairing one app window with one short explanation. Used once; it is not a card style to repeat.

### Permission Steps
Three joined blocks, darker to brighter burgundy as the power grows. Each names the permission, its default, and the exact tools.

### Logo Grid
Four across, divided by Line rules rather than boxed. A 52px Berry logo, the name, then how you sign in and whether it can pause.

### Version List
Native `details` rows between thin Ink rules. A drawn plus turns 45 degrees when open.

### Navigation
The app icon and name, then plain text links at weight 500, underlined on hover. No bar background and no button. Section links drop out on phones.

## Do's and Don'ts

### Do:
- **Do** let the visitor press something and see the result.
- **Do** give each section one flat colour from the palette.
- **Do** say in words anything the lamp or a colour shows.
- **Do** keep the install command and download link working without JavaScript.
- **Do** redraw `wall.webp` and `og.png` when the wall changes, and record new images in `site/img/README.md`.
- **Do** use Ink focus rings on light backgrounds; Lamp rings only show up on the dark bands.

### Don't:
- **Don't** add a colour that is not in the icon, except a cloud's own colour on its machine.
- **Don't** put small labels above headings.
- **Don't** imitate the app in HTML; capture it.
- **Don't** put shadows on panels or buttons.
- **Don't** leave anything in `site/` that should not be public. The whole folder is published.
