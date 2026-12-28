#!/usr/bin/env python3
"""Independent structural validator for MS-EMF / EMF+, CFBF ChemDraw OLE, and exported PDFs."""
import sys, struct, zipfile, json, re, os
from collections import Counter

CHEMDRAW_CLSID = bytes.fromhex("216dba412ea0ce118fd90020afd1f20c")

def validate_emf(path_or_bytes, label="emf"):
    data = open(path_or_bytes, "rb").read() if isinstance(path_or_bytes, str) else path_or_bytes
    errs = []
    if len(data) < 88:
        return {"ok": False, "label": label, "errors": ["too short (<88B)"]}
    rtype, rsize = struct.unpack_from("<II", data, 0)
    if rtype != 1:
        errs.append(f"first record is {rtype}, expected EMR_HEADER(1)")
    sig = data[40:44]
    if sig != b" EMF":
        errs.append(f"bad EMF signature {sig!r}")
    nbytes, nrecs, nhandles = struct.unpack_from("<IIH", data, 48)
    bounds = struct.unpack_from("<iiii", data, 8)
    frame = struct.unpack_from("<iiii", data, 24)
    dev_px = struct.unpack_from("<II", data, 72)
    dev_mm = struct.unpack_from("<II", data, 80)
    if nbytes != len(data):
        errs.append(f"header nBytes={nbytes} != actual {len(data)}")

    pos = 0
    rec_count = 0
    counts = Counter()
    emf_plus_recs = Counter()
    emf_plus_getdc = 0
    saw_eof = False
    while pos + 8 <= len(data):
        t, sz = struct.unpack_from("<II", data, pos)
        if sz < 8 or sz % 4 != 0 or pos + sz > len(data):
            errs.append(f"invalid record at offset {pos}: type={t} size={sz}")
            break
        rec_count += 1
        counts[t] += 1
        if t == 70 and sz >= 16:  # EMR_GDICOMMENT
            dsize = struct.unpack_from("<I", data, pos + 8)[0]
            if pos + 12 + dsize > pos + sz:
                errs.append(f"GDICOMMENT dataSize {dsize} exceeds record size {sz} at {pos}")
            elif dsize >= 4 and data[pos+12:pos+16] == b"EMF+":
                epos = pos + 16
                eend = pos + 12 + dsize
                while epos + 12 <= eend:
                    et, eflags, esz, edsz = struct.unpack_from("<HHII", data, epos)
                    if esz < 12 or esz % 4 != 0 or epos + esz > eend:
                        errs.append(f"invalid EMF+ record at {epos}: type=0x{et:04x} size={esz}")
                        break
                    emf_plus_recs[f"0x{et:04x}"] += 1
                    if et == 0x4004:
                        emf_plus_getdc += 1
                    epos += esz
        pos += sz
        if t == 14:  # EMR_EOF
            saw_eof = True
            break
    if not saw_eof:
        errs.append("missing EMR_EOF")
    if pos != len(data):
        errs.append(f"trailing bytes after EOF: {len(data) - pos}")
    if rec_count != nrecs:
        errs.append(f"header nRecords={nrecs} != actual {rec_count}")
    if emf_plus_getdc > 0:
        errs.append(f"WARNING: EmfPlusGetDC emitted {emf_plus_getdc} times (risk of double-painting)")
    fw_pt = (frame[2] - frame[0]) * 72.0 / 2540.0
    fh_pt = (frame[3] - frame[1]) * 72.0 / 2540.0
    return {
        "ok": len([e for e in errs if not e.startswith("WARNING")]) == 0,
        "label": label,
        "bytes": len(data),
        "nRecords": rec_count,
        "nHandles": nhandles,
        "bounds": bounds,
        "frame_001mm": frame,
        "frame_pt": [round(fw_pt, 2), round(fh_pt, 2)],
        "device_px": dev_px,
        "device_mm": dev_mm,
        "gdi_record_types": len(counts),
        "emf_plus_records": dict(emf_plus_recs),
        "errors": errs,
    }

def parse_cfbf(data):
    if len(data) < 512 or data[:8] != b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1":
        return {"ok": False, "errors": ["invalid CFBF header"]}
    ss = 1 << struct.unpack_from("<H", data, 30)[0]
    first_dir = struct.unpack_from("<I", data, 48)[0]
    mfat_start = struct.unpack_from("<I", data, 60)[0]
    fat_secs = [struct.unpack_from("<I", data, 76+4*i)[0] for i in range(109) if struct.unpack_from("<I", data, 76+4*i)[0] < 0xFFFFFFFC]
    fat = []
    for s in fat_secs:
        fat.extend(struct.unpack_from(f"<{ss//4}I", data, (s+1)*ss))
    def read_chain(start, size=None):
        out = bytearray(); cur = start; seen = set()
        while cur < 0xFFFFFFFC and cur not in seen:
            seen.add(cur); out.extend(data[(cur+1)*ss:(cur+2)*ss]); cur = fat[cur]
        return bytes(out[:size] if size is not None else out)
    dir_b = read_chain(first_dir)
    root_clsid = dir_b[80:96]
    root_start, root_size = struct.unpack_from("<II", dir_b, 116)
    mini_stream = read_chain(root_start, root_size) if root_start < 0xFFFFFFFC else b""
    mfat_b = read_chain(mfat_start) if mfat_start < 0xFFFFFFFC else b""
    mfat = struct.unpack(f"<{len(mfat_b)//4}I", mfat_b) if mfat_b else ()
    def read_mini(start, size):
        out = bytearray(); cur = start; seen = set()
        while cur < 0xFFFFFFFC and cur not in seen:
            seen.add(cur); out.extend(mini_stream[cur*64:(cur+1)*64]); cur = mfat[cur]
        return bytes(out[:size])
    streams = {}
    for i in range(0, len(dir_b), 128):
        e = dir_b[i:i+128]
        if e[66] != 2: continue
        nlen = struct.unpack_from("<H", e, 64)[0]
        name = e[:max(0, nlen-2)].decode("utf-16le", errors="replace")
        st, sz = struct.unpack_from("<II", e, 116)
        streams[name] = read_mini(st, sz) if sz < 4096 else read_chain(st, sz)
    errs = []
    if root_clsid != CHEMDRAW_CLSID:
        errs.append(f"unexpected CLSID {root_clsid.hex()}")
    if "CONTENTS" not in streams or not streams["CONTENTS"].startswith(b"VjCD0100"):
        errs.append("missing or invalid CONTENTS VjCD0100 CDX")
    if "\x01CompObj" not in streams:
        errs.append("missing \\x01CompObj")
    progids = []
    comp = streams.get("\x01CompObj", b"")
    for pat in (b"ChemDraw_x64.Document.", b"ChemDraw.Document."):
        idx = comp.find(pat)
        if idx != -1:
            progids.append(comp[idx:comp.find(b"\x00", idx)].decode("ascii", errors="replace"))
    return {
        "ok": len(errs) == 0,
        "clsid_ok": root_clsid == CHEMDRAW_CLSID,
        "progids": progids,
        "streams": {k: len(v) for k, v in streams.items()},
        "raw_streams": streams,
        "errors": errs,
    }

def validate_office(path):
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        oles = [n for n in names if "embeddings/" in n and n.endswith(".bin")]
        emfs = [n for n in names if "media/" in n and n.endswith(".emf")]
        pngs = [n for n in names if "media/" in n and n.endswith(".png")]
        svgs = [n for n in names if "media/" in n and n.endswith(".svg")]
        res = {"path": path, "oles": [], "emfs": [], "pngs": pngs, "svgs": svgs, "eprint_matches_media": None}
        media_emf_bytes = {}
        for e in emfs:
            b = z.read(e)
            media_emf_bytes[e] = b
            res["emfs"].append(validate_emf(b, e))
        for o in oles:
            info = parse_cfbf(z.read(o))
            raw = info.pop("raw_streams", {})
            if "\x03EPRINT" in raw and media_emf_bytes:
                res["eprint_matches_media"] = any(raw["\x03EPRINT"] == b for b in media_emf_bytes.values())
            info["name"] = o
            res["oles"].append(info)
        return res

def validate_pdf_vector(path):
    data = open(path, "rb").read()
    # Decompress FlateDecode streams to count vector path operators vs image XObjects
    import zlib
    img_xobjs = len(re.findall(rb"/Subtype\s*/Image\b", data))
    vec_ops = 0
    for m in re.finditer(rb"stream\r?\n(.*?)\r?\nendstream", data, re.S):
        chunk = m.group(1)
        try:
            chunk = zlib.decompress(chunk)
        except Exception:
            pass
        vec_ops += len(re.findall(rb"(?:^|\s)(?:m|l|c|re|f|f\*|S|s|B|B\*)(?:\s|$)", chunk))
    return {"path": path, "bytes": len(data), "image_xobjects": img_xobjs, "vector_ops": vec_ops, "is_vector": vec_ops > 20}

if __name__ == "__main__":
    if len(sys.argv) < 3:
        print("Usage: validate_artifacts.py <emf|office|pdf> <path>")
        sys.exit(2)
    mode, p = sys.argv[1], sys.argv[2]
    if mode == "emf":
        out = validate_emf(p, os.path.basename(p))
    elif mode == "office":
        out = validate_office(p)
    elif mode == "pdf":
        out = validate_pdf_vector(p)
    else:
        raise SystemExit(f"unknown mode {mode}")
    print(json.dumps(out, indent=2, ensure_ascii=False))
    if isinstance(out, dict) and out.get("ok") is False:
        sys.exit(1)
