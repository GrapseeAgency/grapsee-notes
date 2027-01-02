#!/usr/bin/env python3
"""Check the private Grapsee Paper design ZIP, unpack it and optionally stage native artwork.
Run this on macOS or Linux using Python 3.11+. The command never downloads files.
"""
import argparse
import hashlib
from pathlib import Path
import subprocess
import sys
from zipfile import ZipFile

DIGEST = '93c7dd55b94928c72013d5bce3e75b4b3972bdd07095b1b103016a9545bd0639'
SIZE = 499639739


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('zip', type=Path)
    parser.add_argument('destination', type=Path, help='A new private folder outside the repo')
    parser.add_argument('--inputs', type=Path, help='Authorised local Library export or 132 private pack files')
    parser.add_argument('--repo', type=Path, help='Local Grapsee Notes checkout for native preflight')
    parser.add_argument('--stage-android', action='store_true', help='Stage Android modules as well as verifying them')
    parser.add_argument('--verify-only', action='store_true', help='Only verify the ZIP identity')
    args = parser.parse_args()
    target = args.destination.resolve()
    if args.stage_android and not args.repo:
        parser.error('--stage-android requires --repo')
    if args.repo and not args.inputs:
        parser.error('Native preflight needs --inputs')
    repo = args.repo.resolve(strict=True) if args.repo else None
    if repo and target.is_relative_to(repo):
        parser.error('Keep the artwork outside the Git checkout')
    with args.zip.open('rb') as src:
        if args.zip.stat().st_size != SIZE or hashlib.file_digest(src, 'sha256').hexdigest() != DIGEST:
            raise SystemExit('Unexpected ZIP revision. No files written.')
        print('Verified design archive.', flush=True)
        if args.verify_only:
            return
        src.seek(0)
        with ZipFile(src) as archive:
            names = archive.namelist()
            if len(names) != 20910 or len(set(names)) != len(names):
                raise SystemExit('Unexpected file inventory')
            if any(not (target / name).resolve().is_relative_to(target) for name in names):
                raise SystemExit('Unsafe ZIP path')
            target.mkdir(parents=True, exist_ok=False)
            archive.extractall(target)

    def run(script, *options):
        subprocess.run([sys.executable, target / 'Agent' / script, *options], cwd=target, check=True)

    run('check.py', '--offline')
    if args.inputs:
        run('stage.py', args.inputs.resolve(strict=True))
        if repo:
            run('check.py', '--repo', repo, *(['--stage-android'] if args.stage_android else []))
    print('Read', target / 'START-HERE.md')
    print('Browse', target / 'Browse.html')


if __name__ == '__main__':
    main()
