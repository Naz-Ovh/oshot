# Editor

Press the hotkey to freeze the screen and open the editor over it. The frozen
screen is the capture; you select what you want and copy or save it.

## Selecting

- Drag anywhere to draw a selection. It works in any direction.
- Drag inside the selection to move it.
- Drag one of the eight handles to resize it; the corner and edge cursors change
  to show which way each handle resizes.
- The selection stops at the edges of the screen.

## Keys

| Key | Action |
| --- | --- |
| `Enter` / `Ctrl+C` | copy the selection to the clipboard and close |
| `Ctrl+S` | save the selection as a PNG and close |
| `Esc` | cancel and close |
| arrows | move the selection by 1 pixel |
| `Shift` + arrows | move the selection by 10 pixels |

With no selection, `Enter`, `Ctrl+C` and `Ctrl+S` use the whole screen under the pointer.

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

The toolbar appears under the selection. Pick a tool, a color and a width there,
or use the keys below. Shift while dragging a line or arrow snaps it to 45°
steps; Shift while dragging a rectangle or ellipse keeps it square or round.

| Key | Tool |
| --- | --- |
| `V` | select and move shapes |
| `R` | rectangle |
| `E` | ellipse |
| `L` | line |
| `A` | arrow |
| `P` | pen (freehand) |
| `M` | marker (translucent highlight) |
| `T` | text |
| `B` | numbered badge |
| `U` | blur |
| `X` | pixelate |
| `[` / `]` | thinner / thicker stroke |
| `1`–`8` | palette colors |
| `Delete` / `Backspace` | delete the selected shape |
| `Ctrl+Z` | undo |
| `Ctrl+Shift+Z` or `Ctrl+Y` | redo |

With the Select tool, click a shape to select it, drag it to move it, and press
Delete to remove it. Changing a color or width while a shape is selected
restyles it. Copy and save include the annotations; the dim, border, handles and
toolbar are never exported.

## Text, badges and symbols

- **Text** (`T`): click to place a caret and type. Click an existing text shape
  to edit it. `Backspace` and `Delete` remove one character; `Ctrl+Backspace`
  deletes the previous word; `←`/`→` move the caret one character;
  `Shift+Enter` starts a new line; `Enter`, `Ctrl+Enter`, `Esc` or a click
  elsewhere ends editing. The width setting chooses the text size.
- **Badges** (`B`): each click places the next number (1, 2, 3, …) in a filled
  circle in the current color. Undoing a badge makes its number available again.
- **Symbols**: the star button in the toolbar opens a panel of twelve symbols.
  Click one, then click the image to place it. `Esc` closes the panel.
- The size label above the selection shows its width and height in screen
  pixels; it moves below the selection near the top edge.

Adding, editing, moving, restyling and deleting text, badges and symbols are all
undoable.

## Blur and pixelate

`U` and `X` drag a region that hides private content. The effect is computed
once from the original screenshot at the region's current position, then drawn
from a cached bitmap, so it stays smooth and cheap while you keep editing. Only
a dashed outline shows while you drag; the effect appears on release. Moving the
region or changing the width recomputes it. Shapes drawn after the effect cover
it; shapes drawn before it are hidden underneath. Copy and save include the
effect.
