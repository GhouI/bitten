# Sound

### Compressed sound is decoded by our own code
FFmpeg covers more, but has licences of its own and versions that differ, and a program
would be silent without it. AAC-LC and MP3 have one decoder each, in AudioConverter, and
files are read in one place, `coreaudio/sound_file.c`.

- What cannot be decoded fully is not opened, such as HE-AAC that says so. HE-AAC that
  does not say so plays without its upper half.
- AVFoundation refuses files with a video track, since it would show no picture.
  AudioFile reads their sound.
- Damaged MP3 sound is silence and no error, so that the file plays on.

### A sound file is whole while it is written
The sizes in the file are updated after each write, so a recording survives its program's
crash. `kAudioFilePropertyDeferSizeUpdates` turns that off.

MPEG-4 is the exception: its tables name every packet, so they are written when the file is
closed, and a recording whose program dies before that cannot be opened. Setting the same
property to off writes them each time.

### Gaps in a recording
`AVAssetWriter` encodes a gap as silence, because many readers ignore all but one entry of
an edit list. Compressed packets that are passed through cannot be filled or cut, so the
time table (`stts`) says how long each lasts. Packets that overlap, or trimmed frames in
the middle, are an error.

Small differences are rounding or clock drift and not gaps, or they would click. In a
real-time recording a tenth of a second at once is a gap; less is followed slowly, to 5 ms.

### AVAudioEngine's nodes are pulled
The output asks the nodes before it for samples. Rendering by hand takes the same way, so
tests that compare samples speak for what is heard.

- One lock is held while rendering and while connections change, so a node that was cut off
  is safe to free. What programs ask for often never takes it: a block that is rendering may
  wait for the thread that asks.
- Rates are changed by AudioConverter's filter, not by interpolation. A mixer without a
  format of its own takes the output's, so that sound is converted only once.
- The microphone has a clock of its own. A queue of up to 0.3 s stands between it and the
  output, and loses its oldest frames when full.

### PulseAudio's threaded main loop is used directly
A stop can wake a thread that waits there, which libpulse-simple does not allow. A stop gives
up after half a second **without progress**; that time does not run while a queue is
paused. Starting has no limit, since a device may need seconds to wake up. That the sink is
suspended does not shorten a stop, or sound after a pause would be lost.
