"""Writes lib/data/chat/mt_models.dart: the translation files the app knows,
pinned (path, size, SHA-256 of the unpacked file) from Mozilla's registry.

    python3 tool/mt_models.py <models.json> <empty folder for the files>

Takes the smallest released model of each direction; downloads every file and
checks it against the registry's own hash.
"""
import concurrent.futures as cf
import gzip
import hashlib
import json
import os
import subprocess
import sys

LANGUAGES = 'ar ur hi bn tl id ml ta tr zh ko de fr es ru fa'.split()
ROLES = {'model': 'model', 'lexicalShortlist': 'shortlist', 'vocab': 'vocab', 'srcVocab': 'vocab', 'trgVocab': 'vocab'}
ORDER = ['tiny', 'base-memory', 'base']


def main(registry, folder):
    data = json.load(open(registry))

    def get(path, known):
        out = os.path.join(folder, path.replace('/', '__'))
        if not os.path.exists(out):
            subprocess.run(['curl', '-sSf', '--retry', '4', '-o', out + '.part', data['baseUrl'] + '/' + path], check=True)
            os.rename(out + '.part', out)
        packed = open(out, 'rb').read()
        sha = hashlib.sha256(gzip.decompress(packed)).hexdigest()
        assert known in (None, sha), path
        return path, len(packed), sha

    lines = []
    with cf.ThreadPoolExecutor(8) as pool:
        for pair in [p for l in LANGUAGES for p in (f'{l}-en', f'en-{l}')]:
            models = [m for m in data['models'][pair] if (m['releaseStatus'] or '').startswith('Release')]
            files = min(models, key=lambda m: ORDER.index(m['architecture']))['files']
            jobs = [(ROLES[k], pool.submit(get, files[k]['path'], files[k].get('uncompressedHash'))) for k in ROLES if k in files]
            lines.append(f"  '{pair}': [")
            for role, job in jobs:
                path, size, sha = job.result()
                lines.append(f"    MtFile('{role}', '{path}', {size}, '{sha}'),")
            lines.append('  ],')
    with open('lib/data/chat/mt_models.dart', 'w') as f:
        f.write(HEAD + '\n'.join(lines) + '\n};\n')


HEAD = '''/// The translation files of Firefox (Mozilla, MPL-2.0) the chats translate with
/// on the device, pinned. Written by tool/mt_models.py; not by hand.
library;

class MtFile {
  const MtFile(this.role, this.path, this.size, this.sha256);

  /// 'model', 'shortlist' or 'vocab' (two of them: the source's, then the target's).
  final String role;

  /// In Mozilla's public bucket (supabase/functions/mt reads it from there).
  final String path;

  /// Packed, as downloaded; [sha256] is of the unpacked file.
  final int size;
  final String sha256;
}

/// From or into English only: two other languages go through it.
const mtModels = <String, List<MtFile>>{
'''

if __name__ == '__main__':
    main(*sys.argv[1:])
