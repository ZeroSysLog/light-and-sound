#!/bin/zsh
# 配布した720p版を無音で計測する。全画面再生は行わない。
set -e
cd "${0:A:h}"
exec /usr/bin/python3 -B tools/smooth.py --lab
