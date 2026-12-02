"""Train and reuse site-pair DeRed slice models (Tian et al., 2022, eqs. 1-5)."""
import hashlib
import io
import json
import random
import secrets
import shutil
from collections import defaultdict
from functools import lru_cache
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

import numpy as np
import tensorflow as tf
import tf_keras
from PIL import Image

import model
from predict import SHAPES, read_slice, write_slice


def image_batch(paths, shape):
    return tf.convert_to_tensor(np.concatenate([read_slice(p, shape) for p in paths]))


def mean_features(features):
    return [tf.reduce_mean(v, axis=0, keepdims=True) for v in features]


def mean_l1(left, right):
    return tf.add_n([tf.reduce_mean(tf.abs(a - b)) for a, b in zip(left, right)]) / len(left)


def train_step(nets, optimizer, x, y):
    source_site, target_site, source_brain, target_brain, source_dec, target_dec = nets
    with tf.GradientTape() as tape:
        sx, sy = source_site(x), target_site(y)
        bx, by = source_brain(x), target_brain(y)
        mx, my = mean_features(sx), mean_features(sy)
        site_loss = mean_l1(sx, mx) + mean_l1(sy, my)
        brain_loss = mean_l1(bx, by)
        # The site factor is shared across subjects at this anatomical position.
        mx = [tf.broadcast_to(m, tf.shape(v)) for m, v in zip(mx, sx)]
        my = [tf.broadcast_to(m, tf.shape(v)) for m, v in zip(my, sy)]
        def mse(truth, decoded):
            return tf.reduce_mean(tf.square(truth - decoded))
        own = mse(x, source_dec(mx + bx)) + mse(y, target_dec(my + by))
        crossed = mse(x, source_dec(mx + by)) + mse(y, target_dec(my + bx))
        loss = 5 * site_loss + 10 * brain_loss + 10 * own + 20 * crossed
        tf.debugging.check_numerics(loss, "Nonfinite DeRed training loss")
    variables = [w for net in nets for w in net.trainable_variables]
    gradients = tape.gradient(loss, variables)
    updates = [(tf.debugging.check_numerics(g, "Nonfinite gradient"), w)
               for g, w in zip(gradients, variables) if g is not None]
    optimizer.apply_gradients(updates)
    return float(loss)


def training_groups(job):
    groups = defaultdict(list)
    for src, dst, position in zip(job["train_source"], job["train_target"],
                                  job["train_positions"], strict=True):
        groups[position].append((src, dst))
    return groups


def participant_key(path, salt=""):
    # The same filename denotes the same traveller at every position.
    return hashlib.sha256((salt + Path(path).stem.casefold()).encode("utf-8")).hexdigest()


def png_rgb(path):
    with Image.open(path) as img:
        if img.format != "PNG" or img.mode not in ("L", "RGB"):
            raise ValueError(f"Expected an 8-bit grayscale or RGB PNG: {path}")
        return np.asarray(img.convert("RGB"), dtype=np.float64)


def paired_offset_sum(pairs):
    """Sum target minus source exactly on the native 8-bit PNG grid."""
    total = None
    for source, target in pairs:
        before, reference = png_rgb(source), png_rgb(target)
        if before.shape != reference.shape or (total is not None and total.shape != before.shape):
            raise ValueError("Training pairs must share the same registered pixel grid")
        if total is None:
            total = np.zeros_like(before)
        total += reference - before
    # Each difference is an integer. Store the smallest signed type that fits both signs.
    max_abs = int(np.max(np.abs(total)))
    return total.astype(np.min_scalar_type(-max_abs - 1))


def read_paired_offset(bundle, meta, index):
    with bundle.open(f"offset-{index}.npy") as stream:
        stored = np.load(stream, allow_pickle=False)
    encoding = meta.get("paired_offset_encoding", "mean")
    if encoding == "sum":
        return stored / meta["pair_counts"][index]
    if encoding == "mean":
        return stored
    raise ValueError(f"Unsupported paired offset encoding: {encoding}")


def fit(job, archive):
    shape = SHAPES[job["orientation"]]
    random.seed(42)
    tf.random.set_seed(42)
    rng = np.random.default_rng(42)
    nets = [constructor(shape, 32, site)
            for constructor in (model.getSiteFactorEncoder, model.getBranFactorEncoder, model.getDecoder)
            for site in ("source", "target")]
    optimizer = tf_keras.optimizers.Adam(learning_rate=1e-4)
    groups = training_groups(job)
    positions = sorted(groups)
    for epoch in range(job["epochs"]):
        losses = []
        for pos in rng.permutation(positions):
            pairs = groups[pos]
            # At least two different pairs per batch for the within-site loss.
            order = rng.permutation(len(pairs))
            for indices in np.array_split(order, max(1, len(order) // 2)):
                x, y = zip(*(pairs[i] for i in indices))
                losses.append(train_step(nets, optimizer, image_batch(x, shape), image_batch(y, shape)))
        print(f"Epoch {epoch + 1}/{job['epochs']} mean loss {np.mean(losses):.7g}", flush=True)

    meta = {"format": "SeeCAT-DeRed-1", "source_site": job["source_site"],
            "target_site": job["target_site"], "orientation": job["orientation"],
            "positions": positions, "pair_counts": [len(groups[p]) for p in positions],
            "epochs": job["epochs"], "seed": 42, "last_epoch_mean_loss": float(np.mean(losses))}
    if job.get("store_training_id_hashes", False):
        salt = secrets.token_hex(16)
        meta["training_id_salt"] = salt
        meta["training_id_hashes"] = sorted({participant_key(p, salt) for p in job["train_source"]})
    if job.get("validation_target") is not None:
        meta["paired_offset_baseline"] = True
        meta["paired_offset_encoding"] = "sum"
    with ZipFile(archive, "x") as bundle:
        for net, name in ((nets[2], "brain.h5"), (nets[5], "decoder.h5")):
            checkpoint = archive.parent / name
            net.save_weights(str(checkpoint))
            bundle.write(checkpoint, name)
            checkpoint.unlink()
        for i, pos in enumerate(positions):
            total = None
            for _, target in groups[pos]:
                features = nets[1](image_batch([target], shape))
                total = features if total is None else [a + b for a, b in zip(total, features)]
            stream = io.BytesIO()
            np.savez(stream, *[v.numpy() / len(groups[pos]) for v in total])
            bundle.writestr(f"site-{i}.npz", stream.getvalue())
            if meta.get("paired_offset_baseline"):
                offset = io.BytesIO()
                np.save(offset, paired_offset_sum(groups[pos]), allow_pickle=False)
                bundle.writestr(f"offset-{i}.npy", offset.getvalue(), compress_type=ZIP_DEFLATED)
        bundle.writestr("model.json", json.dumps(meta))


def apply_bundle(job, archive):
    shape = SHAPES[job["orientation"]]
    output = Path(job["output"])
    with ZipFile(archive) as bundle:
        meta = json.loads(bundle.read("model.json"))
        if meta["format"] != "SeeCAT-DeRed-1" or any(
                meta[k] != job[k] for k in ("source_site", "target_site", "orientation")):
            raise ValueError("The model's source, target or orientation does not match this run")
        targets = job.get("validation_target")
        if targets is not None:
            train_ids = meta.get("training_id_hashes")
            salt = meta.get("training_id_salt", "")
            if job["mode"] == "train":
                train_ids = [participant_key(p, salt) for p in job["train_source"]]
            if train_ids is not None:
                known = set(train_ids)
                if any(participant_key(p, salt) in known for p in job["source"]):
                    raise ValueError("Validation participant IDs overlap this model's training cohort")
        positions = meta["positions"]
        if not set(job["positions"]).issubset(positions):
            raise ValueError("The model has no training data for one or more application slice positions")
        brain = model.getBranFactorEncoder(shape, 32, "source")
        decoder = model.getDecoder(shape, 32, "target")
        for net, name in ((brain, "brain.h5"), (decoder, "decoder.h5")):
            checkpoint = output / ("apply-" + name)
            with bundle.open(name) as src, checkpoint.open("wb") as dst:
                shutil.copyfileobj(src, dst)
            net.load_weights(str(checkpoint))
            checkpoint.unlink()
        images = defaultdict(list)
        for p, pos in zip(job["source"], job["positions"], strict=True):
            images[pos].append(p)
        for pos, paths in images.items():
            with np.load(io.BytesIO(bundle.read(f"site-{positions.index(pos)}.npz")), allow_pickle=False) as data:
                style = [tf.convert_to_tensor(data[f"arr_{i}"]) for i in range(3)]
            for p in paths:
                features = brain(image_batch([p], shape))
                result = decoder(style + list(features), training=False).numpy()[0]
                folder = output if pos == "." else output / pos
                folder.mkdir(exist_ok=True)
                write_slice(result, shape, folder / ("harmonized_" + Path(p).name))

        if targets is not None:
            @lru_cache(maxsize=1)
            def read_offset(pos):
                return read_paired_offset(bundle, meta, positions.index(pos))

            offset = read_offset if meta.get("paired_offset_baseline") else None
            metrics = paired_metrics(job["source"], targets, job["positions"], output, offset)
            metrics["training_ids_checked"] = train_ids is not None
            (output / "paired-validation.json").write_text(json.dumps(metrics), encoding="utf-8")


def paired_metrics(sources, targets, positions, output, offset_for_position=None):
    """Compare saved PNGs and an optional training-only baseline on the same foreground."""
    errors = defaultdict(list)
    changes = defaultdict(list)
    for src, target, pos in zip(sources, targets, positions, strict=True):
        prediction = output / pos / ("harmonized_" + Path(src).name)
        before, reference, after = (png_rgb(path) for path in (src, target, prediction))
        if before.shape != reference.shape or after.shape != reference.shape:
            raise ValueError("Validation PNGs must use the same registered pixel grid")
        # Keep the same pixel family for both metrics and both stages.
        mask = (before.mean(axis=2) > 15) & (reference.mean(axis=2) > 15)
        if not mask.any():
            raise ValueError("No shared foreground pixels above 15 for paired validation")
        ref = reference[mask]
        stages = []
        images = [before, after]
        if offset_for_position is not None:
            delta = offset_for_position(pos)
            if delta.shape != before.shape or not np.isfinite(delta).all():
                raise ValueError(f"Invalid paired offset grid at position {pos}")
            images.append(np.clip(np.rint(before + delta), 0, 255))
        for image in images:
            pixels = image[mask]
            mean_image_mae = np.abs(pixels.mean(axis=1) - ref.mean(axis=1)).mean()
            rgb_mae = np.abs(pixels - ref).mean(axis=0)
            stages.append([mean_image_mae, *rgb_mae])
        subject = Path(src).stem.casefold()
        errors[subject].append(stages)
        changes[subject].append(np.mean(np.any(before[mask] != after[mask], axis=1)))
    # participant x stage (input, DeRed, optional baseline) x metric (mean image, R, G, B)
    per_subject = np.array([np.mean(values, axis=0) for values in errors.values()])
    mean_image = per_subject[:, :, 0]
    by_channel = per_subject[:, :, 1:]
    pooled = by_channel.mean(axis=2)
    result = {"n_participants": len(errors), "n_slices": len(sources),
            "foreground_change": {
                "mean_pixel_fraction": float(np.mean([np.mean(v) for v in changes.values()])),
                "n_unchanged_participants": sum(not any(v) for v in changes.values()),
                "metric": "Fraction of shared foreground pixels changed in any saved PNG channel; mean over slices then participants"},
            "mae_before": float(mean_image[:, 0].mean()), "mae_after": float(mean_image[:, 1].mean()),
            "n_improved": int(np.sum(mean_image[:, 1] < mean_image[:, 0])),
            "metric": "8-bit mean-channel MAE; source and target both >15; mean over slices then participants",
            "channelwise": {
                "order": ["R", "G", "B"],
                "mae_before": float(pooled[:, 0].mean()), "mae_after": float(pooled[:, 1].mean()),
                "n_improved": int(np.sum(pooled[:, 1] < pooled[:, 0])),
                "mae_before_by_channel": by_channel[:, 0].mean(axis=0).tolist(),
                "mae_after_by_channel": by_channel[:, 1].mean(axis=0).tolist(),
                "metric": "8-bit absolute errors per stored PNG channel; same joint mask and participant weighting"}}
    if offset_for_position is not None:
        result["paired_offset_baseline"] = {
            "channelwise_mae": float(pooled[:, 2].mean()),
            "n_improved_over_input": int(np.sum(pooled[:, 2] < pooled[:, 0])),
            "n_dered_better_than_baseline": int(np.sum(pooled[:, 1] < pooled[:, 2])),
            "method": "source plus mean paired training difference at this position, rounded to 8-bit RGB"}
    return result
