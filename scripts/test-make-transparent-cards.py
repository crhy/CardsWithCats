#!/usr/bin/env python3
# Offline self-test for the Cards With Cats card-asset generator,
# scripts/make_transparent_cards.py. It "removes" a white background by
# adding as much transparency as possible while keeping the same result when
# drawn on top of solid white, and its inline comments document the contract
# with worked examples: solid white becomes fully transparent, solid black is
# unchanged, and red=1, green=0.5, blue=0.5 => red=1, green=0, blue=0,
# alpha=0.5 (components in [0,1]). No run: step invokes the converter, so this
# test - driven by scripts/test-make-transparent-cards.sh - is what keeps that
# contract honest: a regression would otherwise only show up when a human
# notices the rebuilt cards look wrong.
#
# The converter saves webp, whose lossy colour plane drifts by up to 1 on this
# machine's PIL 13.0.0 (measured: the worked example's green 0 -> 1), so every
# channel is asserted with a +/-1 tolerance; white's documented alpha 0 lands
# on alpha 1, the smallest non-zero 8-bit alpha, inside that same tolerance.
# Solid black saves fully opaque, so PIL reopens it as RGB and alpha is
# normalised to 255. Only PIL + the stdlib; fixtures live in a scratch dir
# under build/ that is removed at the end. No network, no sudo.
import importlib.util
import os
import shutil
import sys

from PIL import Image

def load_converter(repo):
    path = os.path.join(repo, 'scripts', 'make_transparent_cards.py')
    spec = importlib.util.spec_from_file_location('make_transparent_cards', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.convert

def convert_case(convert, scratch, name, pixel):
    src = os.path.join(scratch, name + '.png')
    dst = os.path.join(scratch, name + '.webp')
    Image.new('RGBA', (1, 1), pixel).save(src)
    convert(src, dst)
    with Image.open(dst) as out:
        return out.convert('RGBA').getpixel((0, 0))

def check(failures, name, pixel, want, tolerance=1):
    ok = all(abs(got - exp) <= tolerance for got, exp in zip(pixel, want))
    if ok:
        print('  ok   %s: %s within +/-%d of %s' % (name, pixel, tolerance, want))
    else:
        print('  FAIL %s: %s not within +/-%d of %s' % (name, pixel, tolerance, want))
        failures.append(name)

def main():
    here = os.path.dirname(os.path.abspath(__file__))
    repo = os.path.dirname(here)
    convert = load_converter(repo)

    scratch = os.path.join(repo, 'build', 'make-transparent-cards-test.%d' % os.getpid())
    os.makedirs(scratch)
    failures = []
    try:
        # Solid white -> fully transparent: documented "red=1, green=1,
        # blue=1 => alpha=0, rgb=<anything>". The script writes the smallest
        # non-zero 8-bit alpha (1), which composites on solid white to within
        # 1/255 of white, so alpha 0 is asserted with the same +/-1 tolerance.
        check(failures, 'solid white -> alpha 0',
              convert_case(convert, scratch, 'white', (255, 255, 255, 255)),
              (0, 0, 0, 0))
        # Solid black -> unchanged: alpha 255, rgb 0.
        check(failures, 'solid black -> unchanged',
              convert_case(convert, scratch, 'black', (0, 0, 0, 255)),
              (0, 0, 0, 255))
        # The worked example red=1, green=0.5, blue=0.5 => red=1, green=0,
        # blue=0, alpha=0.5, in 8-bit: 255,128,128 -> 255,0,0 with alpha 127.
        check(failures, 'worked example 255,128,128 -> 255,0,0 alpha 127',
              convert_case(convert, scratch, 'example', (255, 128, 128, 255)),
              (255, 0, 0, 127))
    finally:
        shutil.rmtree(scratch)

    if failures:
        print('make_transparent_cards.py broke its documented contract: %s' % ', '.join(failures))
        return 1
    print('PASS: card converter white/alpha contract, black passthrough and worked example hold')
    return 0

if __name__ == '__main__':
    sys.exit(main())
