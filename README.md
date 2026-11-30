# Trackpad Strings

Trackpad Strings turns a Mac trackpad into a fullscreen, polyphonic plucked-string instrument. Each finger gets a position marker and a voice. Slide into another tile to change notes, or hold several touches to play a chord.

## Run

On macOS 15 or later with Swift 6, open Terminal in the repository and run:

```sh
./run.sh
```

The script builds and launches `Trackpad Strings.app` from `.build`. It uses AppKit, Core Graphics, and AVFoundation with no external dependencies. Press Esc to leave full screen, Control–Command–F to reenter, or Command–Q to quit.

While the app is active in full screen, it hides and locks the shared pointer. Leaving full screen or switching apps restores the pointer to where it was before capture. Returning to the fullscreen app locks it again.

## Play

Columns map left to right to C, D, E, F, G, A, and B. The back of the trackpad is the high octave, and the edge nearest you is the low octave.

| Trackpad row | Notes | Keyboard |
| --- | --- | --- |
| Back | C5 through B5 | Q W E R T Y U |
| Middle | C4 through B4 | A S D F G H J |
| Front | C3 through B3 | Z X C V B N M |

A light touch starts the string quietly. On Force Touch hardware, physically click and vary your pressure to bring up the volume of every note. The **Force** meter shows the shared normalized AppKit pressure. The quiet baseline lets touch and keyboard notes sound before AppKit reports pressure.

Use `./test.sh` to check the grid, polyphonic pitches, pressure-to-volume mapping, and envelopes.

## Brand assets

The interface follows LucioIP 2.1.0. The bundled monogram, shaft, and app icon are exports from the LucioIP brand kit. Bricolage Grotesque, IBM Plex Sans, and IBM Plex Mono ship with their Open Font Licenses.
