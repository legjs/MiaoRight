#!/usr/bin/env python3
"""Export license notices from cargo metadata for the vendored Dufs helper."""
import json
from pathlib import Path
import shutil
import sys

metadata=json.loads(Path(sys.argv[1]).read_text())
packages={p['id']:p for p in metadata['packages']}
nodes={n['id']:n for n in metadata['resolve']['nodes']}
seen=set()
def visit(node):
    if node in seen:return
    seen.add(node)
    for dep in nodes[node]['deps']:
        if any(k['kind'] != 'dev' for k in dep['dep_kinds']):visit(dep['pkg'])
visit(metadata['resolve']['root'])
destination=Path('ThirdParty/dufs/licenses');destination.mkdir(exist_ok=True)
notices=['# Dufs dependency notices','', 'Dufs is distributed under the MIT option of its upstream license. The dependencies below retain their own licenses. Build-only dependencies may also be included.','']
for key in sorted(seen,key=lambda key:(packages[key]['name'],packages[key]['version'])):
    package=packages[key]
    if package['name']=='dufs':continue
    name=f"{package['name']}-{package['version']}"
    notices += [f"## {name}",f"License: {package.get('license') or 'See bundled license'}",f"Source: {package.get('repository') or 'https://crates.io/crates/'+package['name']}",'']
    folder=Path(package['manifest_path']).parent
    license_files=[p for p in folder.iterdir() if p.is_file() and (p.name.lower().startswith(('license','copying','notice')))]
    for source in license_files:
        target=destination/name/source.name;target.parent.mkdir(exist_ok=True);shutil.copyfile(source,target)
(destination/'NOTICE.md').write_text('\n'.join(notices))
print(f'Exported notices for {len(seen)-1} dependencies.')
