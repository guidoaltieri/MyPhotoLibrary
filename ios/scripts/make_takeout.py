#!/usr/bin/env python3
"""Un'esportazione finta di Google Takeout, con foto diverse da quelle nel simulatore: make_takeout.py CARTELLA_FOTO ARCHIVIO.zip ATTESE"""
import json
import pathlib
import sys
import zipfile

seed, out, expected = map(pathlib.Path, sys.argv[1:])
expected.mkdir(parents=True, exist_ok=True)
root = "Takeout/Google Foto/Foto da 2022"
names = [f"IMG_{n}.JPG" for n in (1002, 1007, 1030, 1033, 1048, 1052)] + ["VID_2001.MP4"]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("Takeout/Drive/grande.bin", b"\0" * 30_000_000, zipfile.ZIP_STORED)
    for k, n in enumerate(names):
        body = (seed / n).read_bytes() + b"takeout"      # gli stessi disegni, ma altri file
        name = n.replace("IMG_", "PXL_").replace("VID_", "PXL_V")
        z.writestr(f"{root}/{name}", body)
        (expected / name).write_bytes(body)
        d = {"title": name, "photoTakenTime": {"timestamp": str(1655000000 + k * 2_700_000)}, "geoData": {"latitude": 0.0, "longitude": 0.0}}
        if k == 0:
            d |= {"description": "Al parco", "favorited": True, "geoData": {"latitude": 48.8606, "longitude": 2.3376}}
            z.writestr(f"Takeout/Google Foto/Album/{name}", body)
        z.writestr(f"{root}/{name}.supplemental-metadata.json", json.dumps(d))
    z.writestr(f"{root}/cestino.jpg", b"eliminata")
    z.writestr(f"{root}/cestino.jpg.json", json.dumps({"title": "cestino.jpg", "trashed": True}))
