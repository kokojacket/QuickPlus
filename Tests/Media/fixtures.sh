#!/bin/bash
# Synthetic test data only. No network, no microphone, no Finder integration.
set -euo pipefail
cd "$1"
encode() { ffmpeg -nostdin -v error "$@"; }
audio() {
  encode -f lavfi -i 'sine=frequency=523:sample_rate=44100:duration=2.4' -map 0:a \
    -threads 1 -metadata title=QuickPlus -metadata artist=Test "$@"
}
audio -c:a libmp3lame ok.mp3
audio -c:a aac ok.m4a
audio ok.wav
audio ok.flac
audio ok.aiff
audio -ac 2 -c:a vorbis -strict experimental ogg.ogg
audio -c:a libopus opus.opus
audio -c:a wmav2 wm.wma
audio -c:a wavpack pack.wv
audio -c:a flac matroska.mka
audio -c:a flac -f ogg ogg-flac.oga
printf 'bad file' > bad.ogg
encode -f lavfi -i 'testsrc2=s=160x90:r=24:d=2.4' -an -c:v libx264 \
  -threads 1 -g 24 -pix_fmt yuv420p silent.mp4
encode -i silent.mp4 -i ok.m4a -map 0:v -map 1:a -c copy native.mp4
encode -i silent.mp4 -i opus.opus -map 0:v -map 1:a -c copy opus.mp4
encode -i silent.mp4 -i ok.wav -map 0:v -map 1:a -c:v copy -c:a dca -strict -2 dts.mp4
encode -i native.mp4 -threads 1 -c:v libvpx-vp9 -deadline realtime -speed 6 -c:a copy vp9.mp4
printf '1\n00:00:00,100 --> 00:00:02,300\nTest subtitle\n' > test.srt
encode -i native.mp4 -i ok.m4a -i test.srt -map 0:v -map 0:a -map 1:a -map 2:s \
  -c copy -metadata:s:a:0 language=eng -metadata:s:a:1 language=jpn \
  -metadata:s:s:0 language=eng -disposition:a:0 default -disposition:a:1 0 tracks.mkv
