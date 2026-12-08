"""Exercise the opaque torch renderer with generated test geometry."""
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'work'))
from mode8 import build
from mode8.provenance import identity
from mode8.trace import Trace

BITMAP = (0x6000, 0xE000)
SCREEN = (0x4000, 0xCC00)


def fixture():
    x, y = 12 * 256 + 128, 10 * 256 + 128
    return {
        'scene': {
            'schema': '3dvibe64-mode8-map-v1', 'size': [32, 32],
            'solid': [int(xx in (0, 31) or yy in (0, 31)
                          or (xx == 15 and 14 <= yy <= 18))
                      for yy in range(32) for xx in range(32)],
            'floor': [0] * 1024, 'ceiling': [128] * 1024,
            'initial': [x, y, 0, 32, 0], 'eyeHeight': 32,
            'doors': [], 'ramps': [],
        },
        'navigation': {'camera': [x, y, 0], 'nodes': [[x, y], [x, y + 1024]]},
    }


def start(directory):
    trace = Trace(directory, 'mono-opaque', {})
    memory = trace.c.memory
    for screen in SCREEN:
        memory[screen:screen + 1000] = [0xbb] * 1000
    return trace


def view(trace, pose, bank):
    memory = trace.c.memory
    shown = bank ^ 1
    other = bytes(memory[BITMAP[shown]:BITMAP[shown] + 8000])
    other_ink = bytes(memory[SCREEN[shown]:SCREEN[shown] + 1000])
    memory[6] = bank
    for address, coordinate in zip((0x26, 0x28, 0x2a), pose):
        memory[address:address + 2] = coordinate.to_bytes(2, 'little')
    for phase in trace.phases:
        trace.execute(trace.l[phase], instrument=False)
    assert other == bytes(memory[BITMAP[shown]:BITMAP[shown] + 8000])
    assert other_ink == bytes(memory[SCREEN[shown]:SCREEN[shown] + 1000])
    data = bytes(memory[BITMAP[bank]:BITMAP[bank] + 8000])
    ink = bytes(memory[SCREEN[bank]:SCREEN[bank] + 1000])
    return data, ink


def verify(root):
    scene = root / 'map.json'
    data = fixture()
    build.save(scene, data)
    x, y, _ = data['navigation']['camera']
    poses = [(x, y, 0), (x, y + 256, 65), (x, y + 512, 96), (x, y, 0)]
    for run in ('interactive', 'auto'):
        for mask in ('circle', 'off'):
            out = root / f'{run}-{mask}'
            summary = build.build(scene, out, run=run, lighting='torch', torch_mask=mask)
            assert summary['viewport'] == [160, 200]
            assert summary['lighting']['mask'] == mask
            assert summary['codeLowBytes'] < 0x2f00-0x80d
            assert identity(out, 'pal')['fontSHA256'] is None
            trace = start(out)
            views = []
            for n, pose in enumerate(poses):
                bank = n & 1
                bitmap, ink = view(trace, pose, bank)
                assert (bitmap, ink) == view(start(out), pose, bank)
                views.append((bitmap, ink))
                right_eight = [bitmap[r * 320 + 256:(r + 1) * 320] for r in range(25)]
                assert any(byte for row in right_eight for byte in row) == (mask == 'off')
                if mask == 'circle':
                    assert all(bitmap[column * 8:column * 8 + 4] == bytes(4)
                               for column in range(40))
                    assert all(bitmap[7684 + column * 8:7688 + column * 8] == bytes(4)
                               for column in range(40))
            assert views[0] == views[-1] and views[0] != views[1]
    for options, message in (
        ({'torch_mask': 'off'}, 'MODE8_TORCH_MASK'),
        ({'lighting': 'torch', 'distance_fade': 'dither'}, 'MODE8_TORCH_FADE'),
    ):
        out = root / message
        try:
            build.build(scene, out, **options)
        except ValueError as exc:
            assert message in str(exc)
        else:
            raise AssertionError(f'Unsupported combination was assembled: {options}')
        assert not out.exists()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='mode8-torch-regression-') as directory:
        verify(Path(directory))
    print('MODE8 TORCH PASS: four builds, alternating buffers, clipping and validation')
