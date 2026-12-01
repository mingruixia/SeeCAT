"""Train and reuse site-pair DeRed slice models (Tian et al., 2022, eqs. 1-5)."""
import io
import json
import random
import shutil
from collections import defaultdict
from pathlib import Path
from zipfile import ZipFile

import numpy as np
import tensorflow as tf
import tf_keras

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
        bundle.writestr("model.json", json.dumps(meta))


def apply_bundle(job, archive):
    shape = SHAPES[job["orientation"]]
    output = Path(job["output"])
    with ZipFile(archive) as bundle:
        meta = json.loads(bundle.read("model.json"))
        if meta["format"] != "SeeCAT-DeRed-1" or any(
                meta[k] != job[k] for k in ("source_site", "target_site", "orientation")):
            raise ValueError("The model's source, target or orientation does not match this run")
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
