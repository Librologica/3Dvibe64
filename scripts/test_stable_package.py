"""Stable source SDK distribution and runtime provenance."""
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def main():
    version = (ROOT / 'VERSION').read_text().strip()
    assert re.fullmatch(r'\d+\.\d+\.\d+', version)
    release = json.loads((ROOT / 'RELEASE.json').read_text())
    manifest = json.loads((ROOT / 'PACKAGE-MANIFEST.json').read_text())
    qualification = json.loads((ROOT / release['qualification']).read_text())
    assert release['version'] == qualification['version'] == manifest['package']['version'] == version
    assert release['stable'] and release['classification'] == 'stable'
    assert release['plannedTag'] == f'v{version}'
    assert release['sourceOnly'] and not release['demosIncluded'] and not release['benchmarksIncluded']
    assert not manifest['package']['prerelease'] and not manifest['package']['precompiledPrograms']
    for name, digest in qualification['runtimeSourceSHA256'].items():
        assert hashlib.sha256((ROOT / name).read_bytes()).hexdigest().upper() == digest.upper(), name
    forbidden = {'.prg', '.sid', '.d64', '.tap', '.wav', '.mp4', '.vsf', '.zip', '.pyc', '.log'}
    assert not any(path.suffix.lower() in forbidden for path in ROOT.rglob('*') if path.is_file())
    assert not any((ROOT / name).exists() for name in ('examples', 'demos', 'benchmarks', 'validation'))
    print('STABLE PACKAGE PASS: runtime manifest, source distribution and release metadata')


if __name__ == '__main__':
    main()
