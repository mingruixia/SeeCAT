"""HUH to ATV inference on the oriented 8-bit PNG slices used by DeRed."""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

import model

SHAPES = {"coronal": (176, 176, 3), "sagittal": (208, 176, 3),
          "transverse": (176, 208, 3)}


def read_slice(path, shape):
    with Image.open(path) as img:
        if img.format != "PNG" or img.mode not in ("L", "RGB"):
            raise ValueError(f"Expected an 8-bit grayscale or RGB PNG: {path}")
        # Match the upstream OpenCV BGR and spatial conventions.
        pixels = np.asarray(img.convert("RGB"))[::-1, :, ::-1].transpose(1, 0, 2)
    if pixels.shape != shape:
        raise ValueError(f"Unexpected slice dimensions {pixels.shape} for {path}, expected {shape}")
    return pixels[None].astype("float32") / 125 - 1


def write_slice(result, shape, output):
    if result.shape != shape or not np.all(np.isfinite(result)):
        raise ValueError(f"Invalid DeRed output for {output}")
    image = ((result + 1) * 125).transpose(1, 0, 2)[::-1, :, ::-1]
    Image.fromarray(np.clip(np.rint(image), 0, 255).astype("uint8")).save(output)


def main(job):
    if job.get("mode") in ("train", "bundle"):
        import paired
        archive = Path(job["output"]) / "dered-model.zip" if job["mode"] == "train" else Path(job["bundle"])
        if job["mode"] == "train":
            paired.fit(job, archive)
        paired.apply_bundle(job, archive)
        return
    shape = SHAPES[job["orientation"]]
    atlas = model.getSiteFactorEncoder(shape, 32, "ATV")
    subject = model.getBranFactorEncoder(shape, 32, "HUH")
    decoder = model.getDecoder(shape, 32, "ATV")
    for net, weights in zip((atlas, subject, decoder), job["weights"], strict=True):
        net.load_weights(weights)
    # Accumulate over reference subjects without keeping the whole cohort on GPU.
    sums = None
    for filename in job["target"]:
        features = atlas(read_slice(filename, shape), training=False)
        sums = features if sums is None else [a + b for a, b in zip(sums, features)]
    style = [s / len(job["target"]) for s in sums]
    for filename in job["source"]:
        brain = subject(read_slice(filename, shape), training=False)
        result = decoder(style + list(brain), training=False).numpy()[0]
        write_slice(result, shape, Path(job["output"]) / ("harmonized_" + Path(filename).name))


if __name__ == "__main__":
    main(json.loads(Path(sys.argv[1]).read_text(encoding="utf-8-sig")))
