"""Run with the DeRed Python environment to check the optional paired validation report."""
import io
import sys
import tempfile
import unittest
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "SeeCAT/+seecat/+harmonize/dered"))
from paired import paired_metrics, paired_offset_sum, read_paired_offset


class TestChannelErrors(unittest.TestCase):
    def test_cancellation_and_participant_weighting(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            sources, targets, positions = [], [], []
            # First participant has two positions, second has one. The first output
            # looks exactly right only after averaging away opposite channel errors.
            for name, pos, source, output in [
                ("a", "p1", (110, 110, 110), (160, 100, 40)),
                ("a", "p2", (110, 110, 110), (100, 100, 100)),
                ("b", "p1", (120, 120, 120), (110, 110, 110)),
            ]:
                for folder, pixel, stem in [
                    ("input", source, name), ("target", (100, 100, 100), name),
                    ("result", output, "harmonized_" + name),
                ]:
                    path = root / folder / pos / (stem + ".png")
                    path.parent.mkdir(parents=True, exist_ok=True)
                    # The second pixel is background in the reference only.
                    image = np.array([[pixel, (0, 0, 0) if folder == "target" else (255, 255, 255)]], dtype="uint8")
                    Image.fromarray(image).save(path)
                sources.append(root / "input" / pos / (name + ".png"))
                targets.append(root / "target" / pos / (name + ".png"))
                positions.append(pos)
            q = paired_metrics(sources, targets, positions, root / "result")
            self.assertEqual((q["mae_before"], q["mae_after"], q["n_improved"]), (15, 5, 2))
            rgb = q["channelwise"]
            self.assertNotIn("paired_offset_baseline", q)
            self.assertEqual(rgb["order"], ["R", "G", "B"])
            self.assertEqual(rgb["mae_before_by_channel"], [15, 15, 15])
            self.assertEqual(rgb["mae_after_by_channel"], [20, 5, 20])
            self.assertEqual((rgb["mae_before"], rgb["mae_after"], rgb["n_improved"]), (15, 15, 1))

            # One participant has a single changed channel in one of two positions.
            for src, pos in zip(sources, positions):
                pixels = np.array(Image.open(src))
                if src.stem == "a" and pos == "p1":
                    pixels[0, 0, 0] += 1
                pixels[0, 1] = 0  # excluded by reference foreground
                dest = root / "changed" / pos / ("harmonized_" + src.name)
                dest.parent.mkdir(parents=True, exist_ok=True)
                Image.fromarray(pixels).save(dest)
            change = paired_metrics(sources, targets, positions, root / "changed")["foreground_change"]
            self.assertEqual(change["mean_pixel_fraction"], 0.25)
            self.assertEqual(change["n_unchanged_participants"], 1)

            offsets = {pos: np.full((1, 2, 3), delta) for pos, delta in [("p1", -20), ("p2", -10)]}
            compared = paired_metrics(sources, targets, positions, root / "result", offsets.__getitem__)
            baseline = compared.pop("paired_offset_baseline")
            self.assertEqual(compared, q)
            self.assertEqual(baseline["channelwise_mae"], 2.5)
            self.assertEqual(baseline["n_improved_over_input"], 2)
            self.assertEqual(baseline["n_dered_better_than_baseline"], 0)

    def test_exact_compact_offset_and_legacy_bundle(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            pairs = []
            for i, (source, target) in enumerate([
                ((100, 200, 15), (90, 150, 30)),
                ((80, 60, 100), (85, 20, 120)),
                ((20, 50, 20), (27, 11, 53)),
                ((26, 250, 20), (26, 249, 80))
            ]):
                paths = []
                for label, pixel in [("input", source), ("target", target)]:
                    path = root / f"{label}{i}.png"
                    Image.fromarray(np.array([[pixel]], dtype="uint8")).save(path)
                    paths.append(path)
                pairs.append(paths)
            sums = paired_offset_sum(pairs)
            self.assertEqual(sums.dtype, np.int16)
            np.testing.assert_array_equal(sums, [[[2, -130, 128]]])
            expected = np.array([[[0.5, -32.5, 32]]], dtype=np.float64)
            self.assertLess(sums.nbytes, expected.nbytes)
            self.assertEqual(paired_offset_sum(pairs[:1]).dtype, np.int8)
            for name, values, meta in [
                ("old", expected, {}),
                ("new", sums, {"paired_offset_encoding": "sum", "pair_counts": [len(pairs)]}),
            ]:
                archive = root / f"{name}.zip"
                stream = io.BytesIO()
                np.save(stream, values, allow_pickle=False)
                with ZipFile(archive, "w", compression=ZIP_DEFLATED) as bundle:
                    bundle.writestr("offset-0.npy", stream.getvalue())
                with ZipFile(archive) as bundle:
                    offset = read_paired_offset(bundle, meta, 0)
                np.testing.assert_array_equal(offset, expected)
                np.testing.assert_array_equal(np.rint(offset + 100), [[[100, 68, 132]]])


if __name__ == "__main__":
    unittest.main()
