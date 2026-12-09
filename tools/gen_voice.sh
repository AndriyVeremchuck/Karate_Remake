#!/bin/sh
# Синтезує голос арбітра (роботизований, у стилі 8-біт): Fight!, Stop!, Victory! в assets/audio/
set -e
for w in fight stop victory; do
  espeak-ng -v en -s 120 -p 35 -a 200 -w /tmp/${w}_raw.wav "$(echo $w | sed 's/^./\U&/')!"
  ffmpeg -y -loglevel error -i /tmp/${w}_raw.wav -ar 22050 -ac 1 -sample_fmt s16 assets/audio/$w.wav
done
