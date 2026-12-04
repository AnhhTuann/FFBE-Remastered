#!/usr/bin/env python3
"""Bake worker entry point for the Godot asset viewer.

Usage: python3 tools/assets/bake_worker.py <repo_root> <build_viewer args...>

Chdirs to <repo_root> and prepends it to sys.path so ``tools.assets``
resolves no matter which directory Godot (or the user) was launched from.
All arguments after <repo_root> are forwarded verbatim to
``tools.assets.build_viewer.main()`` — no shell is involved.
"""
import os
import sys


def main() -> int:
    if len(sys.argv) < 3:
        print("usage: bake_worker.py <repo_root> <build_viewer args...>",
              file=sys.stderr)
        return 2
    repo = os.path.realpath(sys.argv[1])
    forwarded = sys.argv[2:]
    os.chdir(repo)
    sys.path.insert(0, repo)
    # normalize argv[0] so argparse error messages look sane
    sys.argv = [os.path.join(repo, "tools", "assets",
                             "build_viewer.py")] + forwarded
    from tools.assets.build_viewer import main as bv_main
    return bv_main()


if __name__ == "__main__":
    raise SystemExit(main())
