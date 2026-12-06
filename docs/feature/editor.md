# Editor

Press the hotkey to freeze the screen and open the editor over it. The frozen
screen is the capture; you select what you want and copy or save it.

## Selecting

- Drag anywhere to draw a selection. It works in any direction.
- Drag a border of the selection to move it. The border band is 6 logical
  pixels wide.
- Drag one of the eight handles to resize it; the corner and edge cursors change
  to show which way each handle resizes.
- Press outside the selection to start a new selection.
- The selection stops at the edges of the screen.

With no selection, `Enter`, `Ctrl+C` and `Ctrl+S` use the whole screen under the pointer.

## Keys

| Key | Action |
| --- | --- |
| `Enter` / `Ctrl+C` | copy the selection to the clipboard and close |
| `Ctrl+S` | save the selection as a PNG and close |
| `Esc` | close the innermost open thing (see below); with nothing open, cancel and close |
| `Space` | open or close the layers window; while typing, it types a space |
| arrows | move the picked shapes by 1 pixel, or the selection when nothing is picked |
| `Shift` + arrows | move by 10 pixels |
| `C` | Crop tool |
| `V` | Select tool |
| `R` | Rectangle tool |
| `E` | Ellipse tool |
| `L` | Line tool |
| `A` | Arrow tool |
| `P` | Pen tool (freehand) |
| `M` | Marker tool (translucent highlight) |
| `T` | Text tool |
| `B` | Badge tool |
| `U` | Blur tool |
| `X` | Pixelate tool |
| `S` | open or close the symbols panel |
| `[` / `]` | smaller / bigger size for the current target (see Sizes) |
| `1`–`8` | palette colors |
| `Delete` / `Backspace` | delete the picked shapes |
| `Ctrl+A` | pick every visible shape |
| `Ctrl+]` / `Ctrl+[` | bring the picked shapes forward / send them backward |
| `Ctrl+Shift+]` / `Ctrl+Shift+[` | bring the picked shapes to the front / send them to the back |
| `Ctrl+Z` | undo |
| `Ctrl+Shift+Z` or `Ctrl+Y` | redo |

`Esc` closes things from the inside out: the color wheel first, then the symbols
panel and an armed symbol, then the picks, then the layers window. With none of
those open, `Esc` cancels and closes the editor.

While typing text, most keys type text instead. `Enter`, `Esc` or a click
elsewhere ends editing. `Shift+Enter` starts a new line. `Backspace` and
`Delete` remove one character. `Ctrl+Backspace` deletes the previous word.
`←`/`→` move the caret. `Ctrl+C`, `Ctrl+S` and `Ctrl+Z`/`Ctrl+Y` still work and
end editing first.

## Copying

`Enter` or `Ctrl+C` puts the selection on the clipboard as `image/png`. The editor windows
close, but the `oshot` process stays in the background to serve the clipboard.
The copied image stays available until another application copies something
else; then `oshot` exits.

## Saving

`Ctrl+S` writes the selection into the save folder. The default folder is
`~/Pictures/Screenshots`; set `save_dir` in the settings file to use another
folder. Files are named `Screenshot_YYYY-MM-DD_HH-MM-SS.png` in local time; a
second image saved in the same second gets `_2`, then `_3`.

## Annotating

The toolbar appears under the selection, in groups: Crop and Select; Rectangle,
Ellipse, Line, Arrow, Pen and Marker; Text, Badge and Symbols; Blur and
Pixelate; the style chip; Undo, Redo and Layers; Copy, Save and Close.
Resting the pointer on a button for half a second shows its name and key.
The style chip shows the current color; pressing it opens the color wheel
centered on the chip. Shift while dragging a line or arrow snaps it to 45°
steps; Shift while dragging a rectangle or ellipse keeps it square or round.

Copy and save include the annotations. The dim, border, handles, toolbar and
every other overlay are never exported.

### Sizes

Every tool has its own size, in logical pixels. Scrolling the mouse wheel, or
pressing `[` and `]`, resizes the first matching target, in this order: the
text being typed, an armed symbol, the picked shapes, or the active tool.
Each picked shape steps on its own kind's ladder slice. A readout shows the
new value for 1.2 seconds, and consecutive steps merge into one undo step.

| Kind | Size means | Range | Default |
| --- | --- | --- | --- |
| Crop, Select | — | — | — |
| Rectangle, Ellipse | outline width | 1–32 | 4 |
| Line, Arrow, Pen | stroke width | 1–32 | 4 |
| Marker | highlight width | 8–64 | 20 |
| Text | font size | 10–96 | 18 |
| Badge | circle diameter | 16–64 | 28 |
| Symbol | glyph size | 16–96 | 32 |
| Blur | blur radius | 2–32 | 10 |
| Pixelate | block size | 4–40 | 12 |

The settings `width` value is the starting size of the stroke tools only
(Rectangle, Ellipse, Line, Arrow and Pen).

## Color wheel

Right-click anywhere, or press the style chip, to open the color wheel at the
pointer. It holds two rings of 14 color blocks around a center preview of the
hovered or current color. The hovered block pops out with a white outline, and
a label pill names the color and its hex value.

- Drag with the right button held more than 6 pixels, then release over a
  block to pick it. Releasing anywhere else closes the wheel with no change.
- A right press and release without moving leaves the wheel open. A left click
  on a block picks it and closes. A left click elsewhere, or `Esc`, closes it.
- While the wheel is open, the canvas, the toolbar and the layers panel get no
  input, and scrolling is ignored.

Picking a color sets the current color. It also restyles the picked shapes as
one undo step, or the text being typed. The rainbow block at the bottom of the
outer ring is a placeholder: picking it changes nothing.

## Multi-select and the transform box

Finishing a shape picks it: drawn shapes on release, a badge on release, a
placed symbol, and text that ends with text in it. The picked shapes show an
accent transform box with eight square handles. With several shapes picked,
each shape also gets its own outline. A single line or arrow shows two round
end-point handles instead. A single badge with a pointer also gets a round
handle on the pointer tip.

With the Select tool:

- Click a shape to pick it, and drag to move every picked shape.
- `Shift`+click a shape toggles it in or out of the picks.
- Drag empty space to draw a marquee. It picks every visible shape it touches.
  Holding `Shift` keeps the picks that were there before the drag.
- `Ctrl+A` picks every visible shape.

Dragging a transform handle resizes relative to the shapes' geometry box: the
padding between that box and the drawn shapes stays constant, so the opposite
edge does not move. `Shift` on a corner keeps the aspect ratio. Side handles
scale one axis. The minimum box size is 2 logical pixels. Text, badge and
symbol shapes scale their size with the box. Stroke widths and the blur and
pixelate sizes do not change. Blur and pixelate show their dashed outline
while transforming and recompute their effect on release.

Pressing a transform handle wins over every other canvas press. A drawing tool
clears the picks when it starts a new shape. Arrow keys move the picked shapes.
`Delete` deletes them. Restacking with `Ctrl+]`/`Ctrl+[` and their `Shift`
forms moves the picked shapes without changing their relative order. Every
multi-shape move, delete, restyle, restack and resize is one undo step.

## Layers window

`Space` or the Layers toolbar button opens a panel docked to the left edge of
the monitor, 280 logical pixels wide and as tall as the monitor. `Esc` closes
it after the wheel, the symbols panel and the picks.

From top to bottom, the panel shows a header with the shape count, a tool
section, the shape list and a footer. The tool section shows the active tool
or the picked shapes, their size on a slider, and the current color. Dragging
the slider snaps to the nearest size rung and merges into one undo step like
the wheel. Pressing the color swatch opens the color wheel. When nothing can
be sized, only the color line shows.

The list shows the topmost shape first. Each row has an eye button, the kind
icon, the shape name, a color dot, the size in logical pixels, and a delete
button that appears on hover or when the row is picked. Clicking a row picks
that shape. `Shift`-click or `Ctrl`-click toggles it. Hovering a row draws a
dashed outline around its shape. Scrolling over the list moves it 32 logical
pixels per notch; scrolling anywhere else changes the size.

Dragging a row 4 or more pixels reorders it: an accent line shows the drop
gap, and releasing moves the shape there as one undo step and picks it. The
eye button hides or shows the shape. Hidden shapes are not drawn, cannot be
picked, and are not exported. The footer buttons bring the picked shapes to
the front, forward, backward or to the back, and delete them. A footer button
is disabled when nothing is picked or when it would change nothing.

## Text, badges and symbols

- **Text** (`T`): click to place a caret and type. Click an existing text shape
  to edit it. The font size is the Text tool size; scroll or use `[` and `]`
  while typing to change it.
- **Badges** (`B`): each click places the next number (1, 2, 3, …) in a filled
  circle in the current color. Dragging out sets a pointer tip: once the
  pointer is past the circle edge, a cone joins the tip to the circle, with a
  ring inside the edge in a lighter or darker shade of the badge color. The
  number is black on light fills and white on dark fills. `Shift` snaps the
  tip to 45° steps. Releasing finishes the badge as one undo step. Undoing a
  badge makes its number available again.
- **Symbols**: the Symbols toolbar button or `S` opens a panel of twelve
  symbols. Click one to arm it, then click the image to place it. `Esc` closes
  the panel or disarms the symbol.
- The size label above the selection shows its width and height in screen
  pixels; it moves below the selection near the top edge.

Adding, editing, moving, restyling and deleting text, badges and symbols are all
undoable.

## Blur and pixelate

`U` and `X` drag a region that hides private content. The effect is computed
once from the original screenshot at the region's current position, then drawn
from a cached bitmap, so it stays smooth and cheap while you keep editing. Only
a dashed outline shows while you drag; the effect appears on release. Moving the
region or changing its size recomputes it. Shapes drawn after the effect cover
it; shapes drawn before it are hidden underneath. Copy and save include the
effect.