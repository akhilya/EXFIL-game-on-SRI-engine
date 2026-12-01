#!/usr/bin/env python3
"""mkmeta.py <file> <kind> [--id UUID]
Writes <file>.meta with a fresh (or given) UUID and prints the UUID.
Kinds: mesh, texture, shader, material, materialInstance, scene, audioClip, navMesh,
       script, behaviorTree, particleEffect, postProcess, animatedRig... (passed through)
"""
import json
import sys
import uuid

def main():
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    path, kind = sys.argv[1], sys.argv[2]
    asset_id = str(uuid.uuid4())
    if "--id" in sys.argv:
        asset_id = sys.argv[sys.argv.index("--id") + 1]
    meta = {"version": 1, "id": asset_id, "kind": kind}
    if kind == "mesh":
        meta = {"centerOnLoad": False, "id": asset_id, "kind": kind, "version": 1}
    with open(path + ".meta", "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)
        f.write("\n")
    print(asset_id)
    return 0

if __name__ == "__main__":
    sys.exit(main())
