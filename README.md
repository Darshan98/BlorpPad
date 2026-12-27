# BlorpPad

Trackpad shortcuts for your Mac, with a city that wakes up as you raise the brightness and a bird that sings as you raise the volume.

## Build it yourself

```bash
./build.sh
open dist/BlorpPad
```

## Using it

```
INSTALL
1. Drag BlorpPad into your Applications folder and open it.
2. macOS will block it, because it isn't from a registered developer.
   Open System Settings > Privacy & Security, scroll down, click "Open Anyway".
   (On macOS 14: right-click the app, choose Open.)
3. In System Settings > Privacy & Security > Accessibility, turn BlorpPad on.
   This lets an app see and control your input, so only do it if you trust
   whoever sent you this.

A hand icon appears in the menu bar. From there you can pause, quit,
or choose "Start at login".

GESTURES  (double tap = tap, then touch the same spot again)
  Right edge, double tap and slide ...... volume
  Left edge, double tap and slide ....... brightness (built-in screen only)
  Top left / right corner, double tap ... previous / next desktop
  Top centre, double tap ................ Mission Control

Ordinary clicks and taps in those areas are blocked while BlorpPad runs.
Desktop switching needs the Control + arrow shortcuts to be on
(System Settings > Keyboard > Keyboard Shortcuts > Mission Control).

REMOVE
Turn off "Start at login", quit BlorpPad, then delete the app.

It uses undocumented parts of macOS, so a system update could break it.
```
