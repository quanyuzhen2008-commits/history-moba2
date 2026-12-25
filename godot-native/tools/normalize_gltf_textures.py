#!/usr/bin/env python3
import argparse
import glob
import json
import os
import shutil
import struct
import subprocess
import tempfile


KTX2_IDENTIFIER = b"\xABKTX 20\xBB\r\n\x1A\n"
GLB_MAGIC = b"glTF"
JSON_CHUNK = 0x4E4F534A
BIN_CHUNK = 0x004E4942


def read_glb(path):
    data = open(path, "rb").read()
    if len(data) < 20 or data[:4] != GLB_MAGIC:
        raise RuntimeError(f"Not a GLB file: {path}")
    version, declared_length = struct.unpack_from("<II", data, 4)
    if version != 2 or declared_length != len(data):
        raise RuntimeError(f"Invalid GLB header: {path}")
    chunks = []
    offset = 12
    document = None
    while offset < len(data):
        chunk_length, chunk_type = struct.unpack_from("<II", data, offset)
        offset += 8
        chunk_data = data[offset:offset + chunk_length]
        if len(chunk_data) != chunk_length:
            raise RuntimeError(f"Truncated GLB chunk: {path}")
        offset += chunk_length
        if chunk_type == JSON_CHUNK:
            document = json.loads(chunk_data.rstrip(b" \t\r\n\0").decode("utf-8"))
        chunks.append((chunk_type, chunk_data))
    if document is None:
        raise RuntimeError(f"GLB has no JSON chunk: {path}")
    return document, chunks


def write_glb(path, document, chunks):
    json_data = json.dumps(document, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    json_data += b" " * ((4 - len(json_data) % 4) % 4)
    out = bytearray(struct.pack("<4sII", GLB_MAGIC, 2, 0))
    for chunk_type, chunk_data in chunks:
        if chunk_type == JSON_CHUNK:
            chunk_data = json_data
        out.extend(struct.pack("<II", len(chunk_data), chunk_type))
        out.extend(chunk_data)
    struct.pack_into("<I", out, 8, len(out))
    temp_path = path + ".normalized"
    with open(temp_path, "wb") as stream:
        stream.write(out)
    os.replace(temp_path, path)


def get_bin_chunk(chunks):
    for chunk_type, chunk_data in chunks:
        if chunk_type == BIN_CHUNK:
            return chunk_data
    return b""


def ktx2_dimensions(data):
    if len(data) < 28 or not data.startswith(KTX2_IDENTIFIER):
        raise RuntimeError("Invalid KTX2 image header")
    return struct.unpack_from("<II", data, 20)


def png_dimensions(path):
    data = open(path, "rb").read(24)
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        raise RuntimeError(f"Texture extractor did not produce a valid PNG: {path}")
    return struct.unpack_from(">II", data, 16)


def extract_ktx_image(ktx_tool, image_bytes, output_prefix, temp_dir):
    source = os.path.join(temp_dir, os.path.basename(output_prefix) + ".ktx2")
    with open(source, "wb") as stream:
        stream.write(image_bytes)
    existing_files = set()
    for root, _, filenames in os.walk(temp_dir):
        for filename in filenames:
            existing_files.add(os.path.join(root, filename))
    result = subprocess.run([ktx_tool, "extract", "--transcode", "rgba8", "--level", "0", "--layer", "0", "--face", "0", "--depth", "0", source, output_prefix], check=False, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(f"KTX extraction failed for {source}: {result.stderr or result.stdout}")
    candidates = []
    for root, _, filenames in os.walk(temp_dir):
        for filename in filenames:
            candidate = os.path.join(root, filename)
            if candidate in existing_files or candidate == source:
                continue
            if os.path.isfile(candidate) and open(candidate, "rb").read(8) == b"\\x89PNG\\r\\n\\x1a\\n":
                candidates.append(candidate)
    if candidates:
        return sorted(candidates)[0]
    output_entries = []
    for root, directories, filenames in os.walk(temp_dir):
        output_entries.extend(os.path.relpath(os.path.join(root, name), temp_dir) for name in directories + filenames)
    raise RuntimeError(f"KTX extractor did not produce a PNG for {source}; tree={output_entries}; stdout={result.stdout}; stderr={result.stderr}")


def normalize_model(path, ktx_tool):
    document, chunks = read_glb(path)
    binary = get_bin_chunk(chunks)
    images = document.get("images", [])
    converted = 0
    with tempfile.TemporaryDirectory(prefix="gltf-ktx2-") as temp_dir:
        for image_index, image in enumerate(images):
            mime = str(image.get("mimeType", "")).lower()
            image_bytes = None
            if "bufferView" in image:
                view = document["bufferViews"][int(image["bufferView"])]
                start = int(view.get("byteOffset", 0))
                end = start + int(view["byteLength"])
                image_bytes = binary[start:end]
            elif image.get("uri", "").lower().endswith(".ktx2"):
                uri_path = os.path.join(os.path.dirname(path), image["uri"])
                image_bytes = open(uri_path, "rb").read()

            if image_bytes is None:
                continue
            if mime != "image/ktx2" and not image_bytes.startswith(KTX2_IDENTIFIER):
                continue

            source_dimensions = ktx2_dimensions(image_bytes)
            output_prefix = os.path.join(temp_dir, f"image_{image_index}")
            extracted = extract_ktx_image(ktx_tool, image_bytes, output_prefix, temp_dir)
            output_dimensions = png_dimensions(extracted)
            if output_dimensions != source_dimensions:
                raise RuntimeError(f"Texture resolution changed during KTX2 extraction: {source_dimensions} -> {output_dimensions}")
            output_name = os.path.splitext(os.path.basename(path))[0] + f"_texture_{image_index}.png"
            output_path = os.path.join(os.path.dirname(path), output_name)
            shutil.copyfile(extracted, output_path)
            image["uri"] = output_name
            image["mimeType"] = "image/png"
            image.pop("bufferView", None)
            image.pop("byteOffset", None)
            converted += 1
            print(f"[GLTF-TEXTURE] {os.path.basename(path)} image {image_index} -> {output_name}")

    for texture in document.get("textures", []):
        extensions = texture.get("extensions", {})
        basis_extension = extensions.pop("KHR_texture_basisu", None)
        if basis_extension is not None:
            texture["source"] = int(basis_extension["source"])
        if not extensions:
            texture.pop("extensions", None)

    for key in ("extensionsUsed", "extensionsRequired"):
        if key in document:
            document[key] = [name for name in document[key] if name != "KHR_texture_basisu"]
            if not document[key]:
                document.pop(key)

    remaining = json.dumps(document, ensure_ascii=False)
    if "KHR_texture_basisu" in remaining or any(str(image.get("mimeType", "")).lower() == "image/ktx2" for image in images):
        raise RuntimeError(f"KTX2 references remain after conversion: {path}")

    if converted:
        write_glb(path, document, chunks)
        print(f"[GLTF-TEXTURE] Normalized {converted} embedded KTX2 image(s) in {os.path.basename(path)}")
    return converted


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ktx-tool", required=True)
    parser.add_argument("models_dir")
    args = parser.parse_args()
    total = 0
    for filename in sorted(os.listdir(args.models_dir)):
        if filename.lower().endswith(".glb"):
            total += normalize_model(os.path.join(args.models_dir, filename), args.ktx_tool)
    if total < 12:
        raise SystemExit(f"Expected at least 12 embedded KTX2 maps across the supplied vehicle/building assets, converted {total}")
    print(f"[GLTF-TEXTURE] Completed. Converted {total} KTX2 image(s).")


if __name__ == "__main__":
    main()
