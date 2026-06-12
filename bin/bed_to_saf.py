#!/usr/bin/env python3
"""Convert BED/narrowPeak intervals to SAF for featureCounts."""

from __future__ import annotations

import argparse
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--bed", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()

    bed_path = Path(args.bed)
    out_path = Path(args.out)

    with bed_path.open(encoding="utf-8") as bed, out_path.open("w", encoding="utf-8") as out:
        out.write("GeneID\tChr\tStart\tEnd\tStrand\n")
        counter = 0
        for line in bed:
            line = line.rstrip("\n")
            if not line or line.startswith("#") or line.lower().startswith("track"):
                continue
            fields = line.split("\t")
            if len(fields) < 3:
                continue
            chrom = fields[0]
            start = int(fields[1]) + 1
            end = int(fields[2])
            counter += 1
            peak_id = fields[3] if len(fields) > 3 and fields[3] else f"peak_{counter}"
            out.write(f"{peak_id}\t{chrom}\t{start}\t{end}\t.\n")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
