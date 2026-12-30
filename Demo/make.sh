#!/bin/zsh
# Draws the pictures in docs/ again, with the real strip and made-up screenshots. Needs ffmpeg. Shows nothing on the screen.
set -e
cd "${0:A:h}/.."; O=build/demo; rm -rf $O; mkdir -p $O docs
swiftc -Onone -swift-version 5 -target $(uname -m)-apple-macos15.4 $(ls Sources/*.swift | grep -v main.swift) Demo/main.swift -o build/demo-maker
build/demo-maker $O
ffmpeg -v error -y -f concat -i $O/film.txt -vf "fps=25,scale=1290:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" -loop 0 docs/handful.gif
cp $O/permission.png $O/social.png docs/     # the strip in light and dark stays in build/demo
ls -la docs
