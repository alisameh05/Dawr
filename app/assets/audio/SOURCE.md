# Turn chime

`turn_chime.wav` is an original synthesized chime created for Dawr in #70.
It uses no recordings, samples, or third-party audio. The chime is dedicated
to the public domain under [CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/).

The mono 16-bit PCM source was synthesized at 22,050 Hz. It plays a 740 Hz
tone for 150 ms, followed by a 1,110 Hz tone for 210 ms. Each tone uses the
sample formula `round(8500 * sin(2 * pi * frequency * t) * sin(pi * t / duration)^2)`
with `t` equal to the sample index divided by 22,050.
