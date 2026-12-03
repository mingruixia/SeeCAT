"""Validate HERON's native slice lists, invoke Infer.py and verify every reconstruction."""
import ast
import json
import os
from pathlib import Path
import subprocess
import sys

import numpy as np


def slice_bounds(entry):
    constants = {}
    for node in ast.parse(entry.read_text(encoding="utf-8-sig")).body:
        if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
            name = node.targets[0].id
            if name in ("CUTLOWBOND", "CUTHIGHBOND") and isinstance(node.value, ast.Constant):
                constants[name] = node.value.value
    lo, hi = constants.get("CUTLOWBOND"), constants.get("CUTHIGHBOND")
    if type(lo) is not int or type(hi) is not int or not 0 <= lo < hi:
        raise ValueError("Unsupported Infer.py: cannot determine the reconstructed slice range")
    return lo, hi


def prepare(path, split, bounds, reference=None):
    rows = json.loads(path.read_text(encoding="utf-8-sig"))
    groups = {}
    stacks = {}
    clean = []
    lo, hi = bounds
    for row in rows:
        if row["datasplit"] != split:
            continue
        key = str(row["subject"]), str(row["site"])
        if reference is not None and key != reference:
            continue
        image = (path.parent / row["img"]).resolve(strict=True)
        if key not in groups:
            groups[key] = (image, set())
        first, slices = groups[key]
        if first != image:
            raise ValueError(f"Conflicting image paths for {key}")
        raw = str(row["#slice"])
        if not raw.isascii() or not raw.isdecimal():
            raise ValueError(f"Invalid slice index for {key}")
        sid = int(raw)
        if not lo <= sid < hi:
            continue
        if sid in slices:
            raise ValueError(f"Duplicate slice {sid} for {key}")
        slices.add(sid)
        clean.append(dict(row, img=str(image)))
    if not groups:
        raise ValueError(f"No matching {split} images in {path}")
    for key, (image, slices) in groups.items():
        if slices != set(range(lo, hi)):
            raise ValueError(f"Incomplete slice coverage for {key} (expected [{lo}, {hi}))")
        if image not in stacks:
            stack = np.load(image, mmap_mode="r", allow_pickle=False)
            if stack.ndim != 3 or stack.shape[0] < hi or min(stack.shape[1:]) < 1 or stack.dtype.kind not in "fiu":
                raise ValueError(f"Expected a numeric 3-D slice stack covering [{lo}, {hi}): {image}")
            if not np.isfinite(stack[max(0, lo-1):hi+1]).all():
                raise ValueError(f"Nonfinite input in {image}")
            stacks[image] = stack.shape
    return clean, groups


def run(job_path):
    stage = job_path.parent
    job = json.loads(job_path.read_text(encoding="utf-8-sig"))
    entry = Path(job["entry"])
    bounds = slice_bounds(entry)
    application, groups = prepare(Path(job["application"]), "test", bounds)
    reference, _ = prepare(Path(job["reference"]), "train", bounds, (job["subject"], job["site"]))
    test_list, ref_list = stage / "test.json", stage / "reference.json"
    test_list.write_text(json.dumps(application), encoding="utf-8")
    ref_list.write_text(json.dumps(reference), encoding="utf-8")
    out = stage / "predictions"
    out.mkdir()
    subprocess.run([sys.executable, "-B", str(entry), "--checkpoint_path", job["checkpoint"],
                    "--test_datalist_path", str(test_list), "--train_datalist_path", str(ref_list),
                    "--center_site", job["site"], "--ref_subject", job["subject"], "--out_dir", str(out)],
                   cwd=stage, env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"}, check=True)
    outputs = []
    seen = set()
    for file in sorted(out.glob("*.npz")):
        with np.load(file, allow_pickle=False) as data:
            key = str(data["subject"].item()), str(data["site"].item())
            volume = data["rec_3D"]
            if key not in groups or key in seen:
                raise ValueError(f"Unexpected or repeated output for {key}")
            if (volume.ndim != 3 or volume.shape[0] != bounds[1]-bounds[0] or min(volume.shape[1:]) < 1
                    or volume.dtype.kind != "f" or not np.isfinite(volume).all()
                    or volume.min() < -1 or volume.max() > 1):
                raise ValueError(f"Invalid normalized reconstruction for {key}")
            outputs.append(dict(file=file.name, subject=key[0], site=key[1],
                                source=str(groups[key][0]), shape=volume.shape))
            seen.add(key)
    if seen != set(groups):
        raise ValueError("HERON did not reconstruct every application subject and site")
    report = dict(method="HERON", reference_site=job["site"], reference_subject=job["subject"],
                  application_list=job["application"], reference_list=job["reference"],
                  checkpoint=job["checkpoint"], entry=job["entry"], slice_range_zero_based_half_open=bounds,
                  intensity_range=[-1, 1], outputs=outputs)
    (stage / "report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")


if __name__ == "__main__":
    run(Path(sys.argv[1]).resolve())
