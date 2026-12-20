#!/usr/bin/env python3
"""Turn PrometheusRule manifests into plain rule files promtool can read.

The PrometheusRule CR is what the operator loads, so it stays the source of
truth; promtool only understands the bare `groups:` format.
"""
import pathlib
import sys

import yaml


def main(src_dir: str, out_dir: str) -> int:
    out = pathlib.Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    count = 0
    for path in sorted(pathlib.Path(src_dir).glob("*.yaml")):
        for doc in yaml.safe_load_all(path.read_text()):
            if not doc or doc.get("kind") != "PrometheusRule":
                continue
            target = out / f"{doc['metadata']['name']}.rules.yaml"
            target.write_text(yaml.safe_dump(doc["spec"], sort_keys=False))
            count += 1
    if count == 0:
        print(f"no PrometheusRule found in {src_dir}", file=sys.stderr)
        return 1
    print(f"wrote {count} rule file(s) to {out}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: extract-rules.py <rules-dir> <out-dir>")
    sys.exit(main(sys.argv[1], sys.argv[2]))
