#!/bin/zsh
# Photographs every key screen and compares it with the pictures you last accepted.
#   scripts/picture-check.sh                 compare; writes a side by side for everything that changed
#   scripts/picture-check.sh --accept        keep the new pictures as the ones to compare with
#   scripts/picture-check.sh --only 'spot|moment' --phones S --looks light,big
# The pictures never go in the repo (it's public): they live in $CHILI_PICTURES, ~/chili-picture-tests by default.
# It uses a small and a large iPhone simulator, one at a time, and shuts down any it started. Build first, or pass --build.
exec python3 "${0:A:h}/pictures/check.py" "$@"
