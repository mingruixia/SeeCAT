"""Copy a SeeCAT DeRed model ZIP with the training ID metadata removed."""

import argparse
import json
import shutil
from copy import copy
from pathlib import Path
from zipfile import BadZipFile, ZipFile


def strip_training_ids(source: Path, destination: Path) -> tuple[str, ...]:
    """Remove the training ID fields from model.json in a separate ZIP."""
    with ZipFile(source) as original:
        entries = original.infolist()
        names = [entry.filename for entry in entries]
        if names.count("model.json") != 1 or len(set(names)) != len(names):
            raise ValueError("Expected one model.json and unique member names in the model ZIP.")

        metadata = json.loads(original.read("model.json"))
        if not isinstance(metadata, dict) or metadata.get("format") != "SeeCAT-DeRed-1":
            raise ValueError("Expected a SeeCAT-DeRed-1 model bundle.")

        removed = tuple(key for key in ("training_id_hashes", "training_id_salt") if key in metadata)
        for key in removed:
            del metadata[key]

        # Exclusive creation also covers aliases of the input and concurrent exports.
        output = destination.open("xb")
        try:
            with output, ZipFile(output, "w") as result:
                result.comment = original.comment
                for entry in entries:
                    if entry.filename == "model.json" and removed:
                        result.writestr(copy(entry), json.dumps(metadata, ensure_ascii=False).encode("utf-8"))
                    else:
                        with original.open(entry) as payload, result.open(copy(entry), "w") as exported:
                            shutil.copyfileobj(payload, exported)
        except BaseException:
            destination.unlink()
            raise
    return removed


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="existing DeRed model ZIP")
    parser.add_argument("destination", type=Path, help="new ZIP for the exported copy")
    args = parser.parse_args()
    try:
        removed = strip_training_ids(args.source, args.destination)
    except (BadZipFile, OSError, RuntimeError, ValueError) as exc:
        parser.exit(1, f"DeRed export failed: {exc}\n")
    print(f"Wrote {args.destination}. Removed fields: {', '.join(removed) or 'none'}.")


if __name__ == "__main__":
    main()
