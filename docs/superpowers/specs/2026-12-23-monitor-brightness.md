# Monitor brightness

Moves the real brightness of third-party monitors from the Displays panel. Until now Sarvkrit could
only darken the picture it sends them.

*Status: compiled, and tried on one monitor: an LG HDR WQHD in HDR mode, on the HDMI socket of an M5
Pro MacBook Pro running macOS 27.2.1. The checks at the end still need someone to look at the screen.*

## Why it's shaped like this

`BrightnessChannel` already had a `.ddc` case, and `BrightnessControl` said why it was unused: when
this goes wrong it can hang instead of returning an error. That is still true, and most of the design
follows from it.

- **Nothing waits on the main thread.** The event tap lives there. One queue does all the talking.
- **A hung call can't be cancelled, so it is noticed.** If nothing on the queue finishes for four
  seconds, the link is called stuck. Nothing more is sent, and every monitor goes back to dimming,
  which doesn't use the cable. If the call ever returns, opening the panel asks again.
- **Never move the wrong monitor.** A display is matched to a port only when there is exactly one
  candidate on each side.
- **Believe nothing that isn't exactly right.** An empty bus can read back as zeros and report
  success. A reply counts only if every fixed byte and the checksum agree.
- **Ask the monitor even when macOS claims it.** On that LG, macOS's own brightness call accepted
  every value and read it back while the monitor stayed at 26%. So only Apple displays are taken at
  macOS's word. Any other is asked first, and macOS's claim counts only if the monitor doesn't
  answer and isn't in HDR mode. HDR is the likely cause, not a proven one. The claim is real on some
  screens, such as LG's UltraFine, so it isn't dropped altogether.
- **No level until the monitor answers.** The panel says "Asking the monitor…" instead of showing
  100% and then jumping.

## Which monitors

| Connection | Expected |
|---|---|
| USB-C, Thunderbolt or DisplayPort, Apple silicon | Works |
| Built-in HDMI, Apple silicon other than below | Works |
| Built-in HDMI, M1 Macs and the entry-level M2 mini | Dims. Recognised by its converter chip, and nothing is sent to it |
| Any port on an Intel Mac | Works where the graphics driver allows it. Reported not to on the 2018 mini's HDMI |
| DisplayLink, AirPlay, Sidecar | Dims. There is no cable to speak over |
| Apple displays that macOS controls | Unchanged. Never asked over the cable |
| Other displays macOS says it controls | Asked first. If silent, macOS's slider, or dimming in HDR mode |
| Most televisions, and monitors with DDC/CI off | Dims |
| Two identical monitors, no serial numbers | Dims, both |
| HDR mode, or a preset that locks brightness | The monitor may accept the message and ignore it |

The connection rows come from MonitorControl's list of supported displays, not from trying them.
Docks and adapters vary, and some drop these messages.

## When a monitor doesn't answer

| What happens | What Sarvkrit does |
|---|---|
| No answer when first asked | Four tries about 50 ms apart, then macOS's slider where its claim is believed, or else dims and says the monitor didn't answer. Asks again after 3 and 10 seconds, since a waking monitor is slow to listen, and whenever the panel opens |
| It has only just been plugged in | No slider and "Asking the monitor…" for up to 12 seconds, asked every 2, then the row above. The slider appears once it has given the same level twice, at least 1.5 seconds apart, because the first answer can be wrong: the LG says 100% just after it is plugged in, and its real level about two seconds later |
| It says it has no brightness control | Dims and says so. Not retried by itself |
| It stops answering during a drag | Four tries, then the same choice, with dimming starting from 100%. Retried as above |
| It comes back while the picture is dimmed | The dimming is undone and the slider becomes the real one |
| The call never returns | Called stuck, as above |

## Code

| Piece | File, in `Features/Displays` |
|---|---|
| Frames, checksums, replies, scaling (pure) | `DDCMessage.swift` |
| EDID identity, and which port is which display (pure) | `MonitorIdentity.swift` |
| Port protocol, retries | `MonitorPort.swift` |
| Apple silicon, `IOAVService` (private, found with `dlsym`) | `AVServicePort.swift` |
| Intel, `IOI2CInterface` (public) | `FramebufferPort.swift` |
| The queue, dropping overtaken values, noticing a hang | `MonitorLink.swift` |
| What each monitor last said | `BrightnessControl.swift` |
| When to ask, when to ask again | `DisplaysFeature.swift` |

Both ports are always compiled, and each finds nothing on the other kind of Mac. That means an Apple
silicon build at least type-checks the Intel path.

While dragging, only the newest value is sent, and the last one is sent twice because some monitors
lose a message they acknowledged. Switching the feature off leaves the monitor's brightness alone,
as it does for the built-in panel.

## Prior art

MonitorControl, m1ddc and DDC.swift (all MIT) were read for how the calls behave: names, addresses,
timings and which sockets don't work. No code was copied. m1ddc knows a second address that is meant
to reach the M1 HDMI socket. It isn't used here, because MonitorControl's maintainer found that
trying that socket made some monitors misbehave.

## Not confirmed

- That Core Graphics always reports the same maker, model and serial as the monitor's EDID. It does
  on the LG. Where it doesn't, the monitor is never matched. **This is the first thing to look at if
  nothing works.**
- That HDR mode is why macOS's claim was false. The LG was not tried with HDR off, and no UltraFine
  has been tried at all.
- That the converter chip check recognises the M1 HDMI socket.
- Anything on Intel. The Mac this will be tried on is Apple silicon.
- macOS 27 beyond that one Mac and monitor.

## Found on the way

Dimming itself may do nothing on some new Macs. Apple's forums have a report, reproduced by an Apple
engineer on an M5 Max, that the system call Sarvkrit dims with reports success and changes nothing on
M5 Pro, M5 Max and MacBook Neo. It was still open in October. This change makes fewer monitors depend
on dimming, but does not fix it.
<https://developer.apple.com/forums/thread/819331>

## Tests

`MonitorBrightnessTests`: request and reply bytes against values worked out by hand; every byte of a
reply damaged in turn; matching, twins and blank serials; retries; a drag of a hundred values; a
monitor that stops answering; a call that never returns; an answer that is older than the slider; a
monitor plugged back in that is slow to wake. A stand-in port plays the monitor, so these need no hardware.

**By hand, on a real monitor:**

1. The panel shows the same percentage as the monitor's own menu, with no line of small print.
2. Drag from end to end. The backlight follows, and settles where the slider does within a moment.
3. Drag to 0%. The screen is still readable enough to find the slider again.
4. Change the brightness with the monitor's buttons, then reopen the panel. It has the new value.
5. Switch DDC/CI off in the monitor's menu and reopen the panel. It dims and says why. Switch it on
   and reopen. The real slider is back, and the picture is no longer dimmed.
6. Unplug and replug at 50%, then sleep and wake. The slider is back at 50% within about ten
   seconds, and never shows 100% on the way.
7. Type in another app while dragging, and while the monitor is asleep. No keystroke lags.
8. With two monitors, each slider moves its own.
9. Quit Sarvkrit. The monitor keeps its brightness.

## Out of scope

- **Monitor volume.** The same frames with control 0x62, so most of the work is done here. It needs a
  place in the sound features, not another transport.
- The keyboard's brightness keys. They need the event tap, and so Accessibility.
- Telling identical monitors apart by their place in the IO registry.
- Contrast, input switching and power.
