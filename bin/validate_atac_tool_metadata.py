#!/usr/bin/env python3
"""Validate metadata CSV files for ATAC-seq downstream tools."""

from __future__ import annotations

import argparse
import csv
import os
import sys
from pathlib import Path


def parse_csv_list(value: str | None) -> list[str]:
    if not value:
        return []
    return [item.strip() for item in value.split(",") if item.strip()]


def parse_suffix_map(value: str | None) -> dict[str, set[str]]:
    result: dict[str, set[str]] = {}
    if not value:
        return result
    for spec in value.split(";"):
        spec = spec.strip()
        if not spec:
            continue
        if "=" not in spec:
            raise ValueError(f"Invalid suffix spec '{spec}'. Expected column=.ext|.ext2")
        column, suffixes = spec.split("=", 1)
        result[column.strip()] = {
            suffix.strip().lower()
            for suffix in suffixes.split("|")
            if suffix.strip()
        }
    return result


def resolve_path(raw_path: str, launch_dir: Path) -> Path:
    path = Path(raw_path).expanduser()
    if path.is_absolute():
        return path
    return (launch_dir / path).resolve()


def resolve_staged_or_launch_path(raw_path: str, launch_dir: Path) -> Path:
    path = Path(raw_path).expanduser()
    if path.is_absolute():
        return path
    if path.exists():
        return path.resolve()
    return (launch_dir / path).resolve()


def suffix_matches(path: Path, allowed: set[str]) -> bool:
    name = path.name.lower()
    return any(name.endswith(suffix) for suffix in allowed)


def fail(errors: list[str]) -> None:
    print("Metadata validation failed:", file=sys.stderr)
    for error in errors:
        print(f"  - {error}", file=sys.stderr)
    sys.exit(1)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--tool", required=True)
    parser.add_argument("--metadata", required=True)
    parser.add_argument("--required-cols", default="")
    parser.add_argument("--file-cols", default="")
    parser.add_argument("--optional-file-cols", default="")
    parser.add_argument("--non-empty-cols", default="")
    parser.add_argument("--suffix-map", default="")
    parser.add_argument("--genome", default="")
    parser.add_argument("--genome-keys", default="")
    parser.add_argument("--annotation", default="")
    parser.add_argument("--annotation-suffixes", default="")
    parser.add_argument("--launch-dir", default=os.getcwd())
    args = parser.parse_args()

    launch_dir = Path(args.launch_dir).resolve()
    metadata_path = resolve_staged_or_launch_path(args.metadata, launch_dir)
    required_cols = parse_csv_list(args.required_cols)
    file_cols = parse_csv_list(args.file_cols)
    optional_file_cols = parse_csv_list(args.optional_file_cols)
    non_empty_cols = set(parse_csv_list(args.non_empty_cols))
    suffix_map = parse_suffix_map(args.suffix_map)
    genome_keys = set(parse_csv_list(args.genome_keys))
    annotation_suffixes = set(parse_csv_list(args.annotation_suffixes))
    errors: list[str] = []

    if args.genome and genome_keys and args.genome not in genome_keys:
        errors.append(
            f"Unknown genome: {args.genome}. Available genomes: {', '.join(sorted(genome_keys))}"
        )

    if not metadata_path.exists():
        errors.append(f"Metadata file does not exist: {metadata_path}")
        fail(errors)

    with metadata_path.open(newline="", encoding="utf-8-sig") as handle:
        reader = csv.DictReader(handle)
        fieldnames = reader.fieldnames or []
        missing = [column for column in required_cols if column not in fieldnames]
        if missing:
            errors.append(
                f"{args.tool} metadata is missing required columns: {', '.join(missing)}"
            )
            fail(errors)
        rows = list(reader)

    if not rows:
        errors.append(f"{args.tool} metadata has no data rows: {metadata_path}")

    sample_values: list[str] = []
    for index, row in enumerate(rows, start=2):
        sample = (row.get("sample") or "").strip()
        if "sample" in required_cols:
            if not sample:
                errors.append(f"Row {index}: sample is empty")
            else:
                sample_values.append(sample)

        for column in non_empty_cols:
            if column in fieldnames and not (row.get(column) or "").strip():
                errors.append(f"Row {index}: {column} is empty")

        for column in file_cols:
            raw = (row.get(column) or "").strip()
            if not raw:
                errors.append(f"Row {index}: required file column {column} is empty")
                continue
            path = resolve_path(raw, launch_dir)
            if not path.exists():
                errors.append(f"Row {index}: {column} file does not exist: {path}")
            allowed = suffix_map.get(column)
            if allowed and not suffix_matches(path, allowed):
                errors.append(
                    f"Row {index}: {column} has unsupported suffix: {path.name}; "
                    f"allowed: {', '.join(sorted(allowed))}"
                )

        for column in optional_file_cols:
            raw = (row.get(column) or "").strip()
            if not raw:
                continue
            path = resolve_path(raw, launch_dir)
            if not path.exists():
                errors.append(f"Row {index}: optional {column} file does not exist: {path}")
            allowed = suffix_map.get(column)
            if allowed and not suffix_matches(path, allowed):
                errors.append(
                    f"Row {index}: {column} has unsupported suffix: {path.name}; "
                    f"allowed: {', '.join(sorted(allowed))}"
                )

    duplicates = sorted({value for value in sample_values if sample_values.count(value) > 1})
    if duplicates:
        errors.append(f"sample values must be unique; duplicated: {', '.join(duplicates)}")

    if args.annotation:
        annotation = resolve_path(args.annotation, launch_dir)
        if not annotation.exists():
            errors.append(f"featurecounts_annotation does not exist: {annotation}")
        elif annotation_suffixes and not suffix_matches(annotation, annotation_suffixes):
            errors.append(
                f"featurecounts_annotation has unsupported suffix: {annotation.name}; "
                f"allowed: {', '.join(sorted(annotation_suffixes))}"
            )

    if errors:
        fail(errors)

    print(f"{args.tool} metadata OK: {metadata_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
