#!/usr/bin/env python3
"""Reproduce AVDB/Resources/CoverSR.mlpackage (Build 376 — VIPSL PLKSR-Rep, NTIRE 2026 #1).

Source (MIT license):
  https://github.com/Innocentlove321/ntire2026-mobile-realworld-sr-vipsl19
Checkpoint (tag ntire2026-final):
  https://github.com/Innocentlove321/ntire2026-mobile-realworld-sr-vipsl19/releases/download/ntire2026-final/net_g_1000.pth
  SHA-256: 2990afbf1460cf4b6cb6b34a5c2994ec6f4d3a64328565c87bd2fa85b23484af

Dependencies (Python 3.11):
  uv pip install --index-url https://download.pytorch.org/whl/cpu torch==2.7.0
  uv pip install coremltools==9.0 "numpy<2" pillow

Usage:
  python scripts/convert-coversr376.py <vipsl-repo-dir> <net_g_1000.pth> AVDB/Resources/CoverSR.mlpackage [tile=128]
"""
import hashlib
import importlib.util
import shutil
import sys
import types
from pathlib import Path
import numpy as np
import torch
from torch import nn
import coremltools as ct

EXPECTED_SHA = "2990afbf1460cf4b6cb6b34a5c2994ec6f4d3a64328565c87bd2fa85b23484af"


def load_plksr_rep(repo: Path, weights: Path):
    sha = hashlib.sha256(weights.read_bytes()).hexdigest()
    assert sha == EXPECTED_SHA, f"Unexpected checkpoint sha256: {sha}"
    names = [
        "torchvision", "torchvision.ops",
        "basicsr", "basicsr.utils", "basicsr.utils.registry",
        "basicsr.archs", "basicsr.archs.arch_util",
        "plksr_pkg", "plksr_pkg.plksr_arch", "plksr_pkg.plksr_rep_arch",
    ]
    prev = {n: sys.modules.get(n) for n in names}

    class Registry:
        def register(self):
            return lambda cls: cls

    try:
        for n in names[:-2]:
            m = types.ModuleType(n)
            m.__path__ = []
            sys.modules[n] = m
        sys.modules["torchvision"].ops = sys.modules["torchvision.ops"]
        sys.modules["basicsr.utils.registry"].ARCH_REGISTRY = Registry()
        sys.modules["basicsr.archs.arch_util"].trunc_normal_ = nn.init.trunc_normal_
        mods = []
        for n, f in [(names[-2], "plksr_arch.py"), (names[-1], "plksr_rep_arch.py")]:
            spec = importlib.util.spec_from_file_location(n, repo / "plksr/archs" / f)
            mod = importlib.util.module_from_spec(spec)
            sys.modules[n] = mod
            spec.loader.exec_module(mod)
            mods.append(mod)
        net = mods[1].PLKSR_Rep(
            dim=64, n_blocks=12, upscaling_factor=4,
            ccm_type="DCCM", kernel_size=17, split_ratio=0.25, use_ea=True,
        ).eval()
        ckpt = torch.load(weights, map_location="cpu", weights_only=True)
        params = ckpt.get("params_ema", ckpt.get("params", ckpt))
        net.load_state_dict(params, strict=True)
        for m in list(net.modules()):
            if isinstance(m, mods[1].RepConv):
                m.switch_to_deploy()
        mods[0].convert_plk_forward_for_coreml(net)
        return net.eval()
    finally:
        for n in names:
            if prev[n] is None:
                sys.modules.pop(n, None)
            else:
                sys.modules[n] = prev[n]


class Wrap(nn.Module):
    def __init__(self, net):
        super().__init__()
        self.net = net

    def forward(self, x):
        return self.net(x).clamp(0.0, 1.0)


def main():
    repo = Path(sys.argv[1])
    weights = Path(sys.argv[2])
    out = Path(sys.argv[3])
    tile = int(sys.argv[4]) if len(sys.argv) > 4 else 128

    net = load_plksr_rep(repo, weights)
    w = Wrap(net.float()).eval()
    example = torch.rand(1, 3, tile, tile)
    with torch.inference_mode():
        traced = torch.jit.trace(w, example, check_trace=False)

    ml = ct.convert(
        traced,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS17,
        inputs=[ct.TensorType(name="input", shape=(1, 3, tile, tile), dtype=np.float16)],
        outputs=[ct.TensorType(name="output", dtype=np.float16)],
        compute_precision=ct.precision.FLOAT16,
        compute_units=ct.ComputeUnit.ALL,
    )
    ml.author = "JiaHao Deng (VIPSL #19, NTIRE 2026); Core ML export for AVDB"
    ml.short_description = f"VIPSL PLKSR-Rep (NTIRE 2026 #1) x4 super-resolution, tile {tile}"
    ml.user_defined_metadata.update({
        "scale": "4",
        "tile": str(tile),
        "source": "VIPSL-PLKSR-Rep-NTIRE2026",
        "checkpoint": "net_g_1000.pth",
        "sha256": EXPECTED_SHA,
        "params_deployed": "3182320",
        "license": "MIT",
    })
    if out.exists():
        shutil.rmtree(out)
    ml.save(str(out))
    print(f"Saved {out}")


if __name__ == "__main__":
    main()
