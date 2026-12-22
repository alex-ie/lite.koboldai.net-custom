#!/usr/bin/env python3
import argparse
import mmap
import os
import struct
import sys

USAGE_DOC = """
Inspect or patch `<arch>.context_length` in a GGUF model file in-place (~2 ms).

Why:
  `llama-server` clamps per-slot context (`n_ctx_slot`) down to `n_ctx_train`
  (`<arch>.context_length` in GGUF metadata) even when `-c` is set higher.
  Updating this single header integer lifts that cap without touching weights
  or parsing the 32k+ tokenizer vocabulary array.

Scaling Calculation:
  - Standard unscaled RoPE model:
      true_orig_ctx = old_ctx
      rope_scale    = new_ctx / old_ctx
  - Model with baked-in RoPE scaling (`<arch>.rope.scaling.original_context_length`
    or `<arch>.rope.scaling.factor`):
      true_orig_ctx = original_context_length (or round(old_ctx / scaling.factor))
      rope_scale    = new_ctx / true_orig_ctx
    Because CLI `--rope-scaling` replaces (rather than stacks on) GGUF scaling,
    the script computes the total ratio relative to `true_orig_ctx`.

Examples:
  # 1. Inspect architecture, RoPE metadata, and current context_length:
  python3 patch_gguf_ctx.py /path/to/model.gguf

  # 2. Patch context_length in-place to 32768 and update file mtime:
  python3 patch_gguf_ctx.py /path/to/model.gguf 32768

  # 3. Run llama-server directly (works out of the box on modern high-freq_base
  #    models up to moderate extensions):
  llama-server -m /path/to/model.gguf -c 32768 -np 1

  # 4. Optional fallback: add YaRN scaling ONLY if quality degrades past the
  #    original context (--rope-scale is required so freq_scale != 1):
  llama-server -m /path/to/model.gguf -c 32768 -np 1 \\
    --rope-scaling yarn --rope-scale <NEW_CTX / OLD_CTX> --yarn-orig-ctx <OLD_CTX>
"""

# GGUF fixed-size scalar types (type_id -> (byte_size, struct_fmt))
SCALAR_INFO = {
    0: (1, "<B"),   # uint8
    1: (1, "<b"),   # int8
    2: (2, "<H"),   # uint16
    3: (2, "<h"),   # int16
    4: (4, "<I"),   # uint32
    5: (4, "<i"),   # int32
    6: (4, "<f"),   # float32
    7: (1, "<?"),   # bool
    10: (8, "<Q"),  # uint64
    11: (8, "<q"),  # int64
    12: (8, "<d"),  # float64
}

# Known non-RoPE architectures in GGUF
NON_ROPE_ARCHS = {"gpt2", "bert", "nomic-bert", "bloom", "mpt", "falcon", "mamba", "rwkv", "rwkv6"}

def read_or_skip_val(mm: mmap.mmap, pos: int, vtype: int, capture: bool = False):
    if vtype in SCALAR_INFO:
        size, fmt = SCALAR_INFO[vtype]
        val = struct.unpack_from(fmt, mm, pos)[0] if capture else None
        return pos + size, val
    if vtype == 8:  # string
        slen = struct.unpack_from("<Q", mm, pos)[0]
        val = mm[pos + 8 : pos + 8 + slen].decode("utf-8", errors="replace") if capture else None
        return pos + 8 + slen, val
    if vtype == 9:  # array
        atype, count = struct.unpack_from("<IQ", mm, pos)
        pos += 12
        if atype in SCALAR_INFO:
            size, fmt = SCALAR_INFO[atype]
            val = [struct.unpack_from(fmt, mm, pos + i * size)[0] for i in range(count)] if capture else None
            return pos + count * size, val
        vals = [] if capture else None
        for _ in range(count):
            pos, item = read_or_skip_val(mm, pos, atype, capture=capture)
            if capture:
                vals.append(item)
        return pos, vals
    raise ValueError(f"Unsupported GGUF value type: {vtype}")

def get_rope_val(rope_meta: dict, suffix: str):
    return next((v for k, v in rope_meta.items() if k.endswith(suffix)), None)

def patch_ctx(path: str, new_ctx: int | None = None, force: bool = False) -> None:
    mode = "r+b" if new_ctx is not None else "rb"
    access = mmap.ACCESS_WRITE if new_ctx is not None else mmap.ACCESS_READ

    with open(path, mode) as f, mmap.mmap(f.fileno(), 0, access=access) as mm:
        magic, _version, _n_tensors, n_kv = struct.unpack_from("<4sIQQ", mm, 0)
        if magic != b"GGUF":
            raise ValueError(f"Not a valid GGUF file: {path}")

        pos = 24
        arch = None
        ctx_offset = None
        ctx_vtype = None
        rope_meta = {}

        for _ in range(n_kv):
            klen = struct.unpack_from("<Q", mm, pos)[0]
            key = mm[pos + 8 : pos + 8 + klen].decode("utf-8")
            pos += 8 + klen
            vtype = struct.unpack_from("<I", mm, pos)[0]
            pos += 4

            is_arch = key == "general.architecture"
            is_ctx = key.endswith(".context_length")
            is_rope = ".rope." in key

            if is_ctx:
                ctx_offset = pos
                ctx_vtype = vtype

            pos, val = read_or_skip_val(mm, pos, vtype, capture=(is_arch or is_rope))

            if is_arch:
                arch = val
            elif is_rope:
                rope_meta[key] = val

            if arch and ctx_offset is not None and key.startswith("tokenizer."):
                break

        if ctx_offset is None:
            raise KeyError("'<arch>.context_length' metadata key not found in GGUF header")

        fmt = "<I" if ctx_vtype == 4 else "<Q"  # uint32 (4) or uint64 (10)
        old_ctx = struct.unpack_from(fmt, mm, ctx_offset)[0]
        label = f"{arch}.context_length" if arch else "context_length"

        # Determine true pre-scaling training context length
        existing_scaling = get_rope_val(rope_meta, ".rope.scaling.type")
        orig_ctx_meta = get_rope_val(rope_meta, ".rope.scaling.original_context_length")
        scale_factor_meta = get_rope_val(rope_meta, ".rope.scaling.factor")

        has_baked_scaling = bool(existing_scaling and str(existing_scaling).lower() not in ("none", ""))
        if orig_ctx_meta and orig_ctx_meta > 0:
            true_orig_ctx = int(orig_ctx_meta)
        elif has_baked_scaling and scale_factor_meta and scale_factor_meta > 0:
            true_orig_ctx = round(old_ctx / float(scale_factor_meta))
        else:
            true_orig_ctx = old_ctx

        print(f"Architecture: {arch or 'unknown'}")
        print(f"Old {label}: {old_ctx}")
        if true_orig_ctx != old_ctx:
            print(f"True pre-scaling original_context_length: {true_orig_ctx}  <-- base for --yarn-orig-ctx")

        if rope_meta:
            print("RoPE metadata:")
            for rk, rv in rope_meta.items():
                print(f"  {rk} = {rv}")
        else:
            print("RoPE metadata: <none found>")

        # Compatibility checks
        has_rope_dims = get_rope_val(rope_meta, ".rope.dimension_count") is not None
        is_known_non_rope = (arch or "").lower() in NON_ROPE_ARCHS
        warnings = []

        if is_known_non_rope or not has_rope_dims:
            warnings.append(
                f"Model '{arch or 'unknown'}' lacks '<arch>.rope.dimension_count' "
                "(likely learned positional embeddings, ALiBi, or SSM/linear attention). "
                "Patching context_length or applying YaRN may fail at load time or have no effect."
            )

        if has_baked_scaling:
            scaling_str = str(existing_scaling).lower()
            if scaling_str == "longrope":
                warnings.append(
                    "Model uses built-in 'longrope' (custom per-dimension freq_factors tensor). "
                    "Passing CLI --rope-scaling yarn will override its custom frequency table."
                )
            else:
                warnings.append(
                    f"Model already has built-in rope.scaling.type = '{existing_scaling}' "
                    f"(true original context = {true_orig_ctx}). CLI --rope-scaling yarn replaces "
                    "baked-in scaling, so total ratio relative to true original context is calculated below."
                )

        for w in warnings:
            print(f"WARNING: {w}", file=sys.stderr)

        if new_ctx is not None:
            if (is_known_non_rope or not has_rope_dims) and not force:
                print("Aborted: model appears incompatible with RoPE context extension. Re-run with --force to patch anyway.", file=sys.stderr)
                sys.exit(1)

            struct.pack_into(fmt, mm, ctx_offset, new_ctx)
            mm.flush()
            updated_ctx = struct.unpack_from(fmt, mm, ctx_offset)[0]
            total_scale = updated_ctx / true_orig_ctx if true_orig_ctx else 1.0

            print(f"New {label}: {updated_ctx}")
            if updated_ctx > true_orig_ctx:
                print(
                    f"Optional YaRN fallback (if quality degrades past {true_orig_ctx}): "
                    f"--rope-scaling yarn --rope-scale {total_scale:g} --yarn-orig-ctx {true_orig_ctx}"
                )
            else:
                print("Suggested CLI flags: no --rope-scaling needed (target <= true original context)")

    if new_ctx is not None:
        os.utime(path, None)  # Ensure file mtime updates on Linux

def main() -> None:
    parser = argparse.ArgumentParser(
        description=USAGE_DOC,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    parser.add_argument("model", help="Path to the .gguf model file (or shard 00001 for split GGUFs)")
    parser.add_argument("new_ctx", nargs="?", type=int, default=None, help="New context_length integer (omit to inspect only)")
    parser.add_argument("--force", action="store_true", help="Patch context_length even if model lacks RoPE metadata")
    args = parser.parse_args()

    patch_ctx(args.model, args.new_ctx, force=args.force)

if __name__ == "__main__":
    main()

