"""Export Inworld SAVA (inworld/sava) to ONNX and Core ML (.mlpackage).

Wraps SAVA's causal streaming step with flat state tensors and explicit ops
(no aten::unfold, no 4D einsum, no chunked_scan padding) so both ONNX Runtime
and Core ML (fp16 and int8 weight-quantized) export cleanly.

Default step size is 1 native frame = 40 ms (640 samples at 16 kHz), which
matches `sava.Session` bit-for-bit on any clip length (and runs 4 calls per
160 ms chunk). Pass `--frames 4` to export a fused 160 ms (2,560-sample) step.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import time
from pathlib import Path

import coremltools as ct
import coremltools.optimize as cto
import numpy as np
import onnx
import torch
from torch.nn import functional as F

from inworld import sava
from inworld.sava import config as sava_cfg
from inworld.sava import mel as sava_mel
from inworld.sava import model as sava_model_lib
from inworld.sava import modules as sava_modules


STATE_NAMES = (
    "frontend",
    "mixer_tail",
    "mamba0_conv",
    "mamba0_ssm",
    "mamba1_conv",
    "mamba1_ssm",
    "mamba2_conv",
    "mamba2_ssm",
    "attn_k",
    "attn_v",
    "vad_k",
    "vad_v",
    "turn_k",
    "turn_v",
    "prev_speech",
    "frame_offset",
)


def _rms_norm(x: torch.Tensor, weight: torch.Tensor | None, eps: float) -> torch.Tensor:
    y = x * torch.rsqrt(x.pow(2).mean(dim=-1, keepdim=True) + eps)
    if weight is not None:
        y = y * weight
    return y


def _shift_conv(x: torch.Tensor, weight: torch.Tensor, tail: torch.Tensor, seq_len: int, kernel: int) -> torch.Tensor:
    # x: [1, T, C], weight: [C, K], tail: [1, K-1, C]
    joined = torch.cat([tail, x], dim=1)
    y = joined[:, 0:seq_len, :] * weight[:, 0]
    for k in range(1, kernel):
        y = y + joined[:, k : k + seq_len, :] * weight[:, k]
    return y


def _apply_rope(x: torch.Tensor, positions: torch.Tensor, freqs: torch.Tensor, head_dim: int) -> torch.Tensor:
    # x: [1, T, H, D], positions: [T] float32, freqs: [D//2] float32
    half = head_dim // 2
    angles = positions.unsqueeze(1) * freqs.unsqueeze(0)  # [T, D//2]
    cos = angles.cos().unsqueeze(0).unsqueeze(2)  # [1, T, 1, D//2]
    sin = angles.sin().unsqueeze(0).unsqueeze(2)  # [1, T, 1, D//2]
    x1 = x[..., :half]
    x2 = x[..., half:]
    return torch.cat([x1 * cos - x2 * sin, x2 * cos + x1 * sin], dim=-1)


def _reject_own_value(
    out: torch.Tensor,
    values: torch.Tensor,
    alpha: float,
    seq_len: int,
    heads: int,
    kv_heads: int,
    head_dim: int,
) -> torch.Tensor:
    # out: [1, T, Hq, D], values: [1, T, Hkv, D]
    v = values.unsqueeze(3)  # [1, T, Hkv, 1, D]
    z = out.reshape(1, seq_len, kv_heads, heads // kv_heads, head_dim)
    dot = (z * v).sum(dim=-1, keepdim=True)
    norm = (v * v).sum(dim=-1, keepdim=True).clamp_min(1e-12)
    rejected = z - alpha * (dot / norm) * v
    return rejected.reshape(1, seq_len, heads, head_dim)


def _attention_step(
    block: sava_modules.AttentionBlock,
    x: torch.Tensor,
    k_cache: torch.Tensor,
    v_cache: torch.Tensor,
    offset: torch.Tensor,
    freqs: torch.Tensor,
    seq_len: int,
) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    attn = block.attention
    cfg = attn.cfg
    xn = _rms_norm(x, block.attn_norm.weight, block.attn_norm.eps)

    positions = offset.float() + torch.arange(seq_len, dtype=torch.float32, device=x.device)
    qkv = attn.qkvr(xn)
    q, k, v = torch.split(qkv, [attn.q_width, attn.kv_width, attn.kv_width], dim=-1)
    q = q.reshape(1, seq_len, cfg.num_heads, cfg.head_dim)
    k = k.reshape(1, seq_len, cfg.num_kv_heads, cfg.head_dim)
    v = v.reshape(1, seq_len, cfg.num_kv_heads, cfg.head_dim)

    q = _apply_rope(_rms_norm(q, attn.q_norm, attn.eps), positions, freqs, cfg.head_dim)
    k = _apply_rope(_rms_norm(k, attn.k_norm, attn.eps), positions, freqs, cfg.head_dim)

    keys = torch.cat([k_cache, k], dim=1)      # [1, W + T, Hkv, D]
    values = torch.cat([v_cache, v], dim=1)    # [1, W + T, Hkv, D]

    window = cfg.sliding_window
    total_k = window + seq_len
    key_start = offset.float() + float(seq_len - total_k)

    group = cfg.num_heads // cfg.num_kv_heads
    # qh: [1, Hkv, group * T, D], kh: [1, Hkv, W + T, D]
    qh = q.permute(0, 2, 1, 3).reshape(1, cfg.num_kv_heads, group * seq_len, cfg.head_dim)
    kh = keys.permute(0, 2, 1, 3)
    vh = values.permute(0, 2, 1, 3)

    scores = torch.matmul(qh, kh.transpose(-1, -2)) * attn.scale  # [1, Hkv, group*T, W+T]

    query_pos = positions.unsqueeze(1)  # [T, 1]
    key_pos = (key_start + torch.arange(total_k, dtype=torch.float32, device=x.device)).unsqueeze(0)  # [1, W+T]
    dist = query_pos - key_pos  # [T, W+T]
    keep = (dist >= 0.0) & (dist < float(window)) & (key_pos >= 0.0)  # [T, W+T]

    scores = scores.reshape(1, cfg.num_kv_heads, group, seq_len, total_k)
    neg_mask = torch.where(
        keep.unsqueeze(0).unsqueeze(0).unsqueeze(0),
        torch.zeros(1, dtype=torch.float32, device=x.device),
        torch.full((1,), -1e4, dtype=torch.float32, device=x.device),
    )
    scores = (scores + neg_mask).reshape(1, cfg.num_kv_heads, group * seq_len, total_k)
    out = torch.matmul(torch.softmax(scores, dim=-1), vh)  # [1, Hkv, group*T, D]
    out = out.reshape(1, cfg.num_heads, seq_len, cfg.head_dim).permute(0, 2, 1, 3)

    if cfg.xsa:
        out = _reject_own_value(out, v, cfg.xsa_alpha, seq_len, cfg.num_heads, cfg.num_kv_heads, cfg.head_dim)

    attended = attn.wo(out.reshape(1, seq_len, attn.q_width))
    h = x + attended

    # SwiGLU MLP
    mn = _rms_norm(h, block.mlp_norm.weight, block.mlp_norm.eps)
    gate, up = torch.chunk(block.mlp.w13(mn), 2, dim=-1)
    h = h + block.mlp.w2(F.silu(gate) * up)

    new_k = keys[:, seq_len:, :, :]
    new_v = values[:, seq_len:, :, :]
    return h, new_k, new_v


def _mamba_step(
    block: sava_modules.MambaBlock,
    x: torch.Tensor,
    conv_tail: torch.Tensor,
    ssm: torch.Tensor,
    seq_len: int,
) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    mixer = block.mixer
    cfg = mixer.cfg
    xn = _rms_norm(x, block.mixer_norm.weight, block.mixer_norm.eps)

    z, xbc_raw, dt = torch.split(
        mixer.in_proj(xn),
        [mixer.inner, mixer.conv_dim, mixer.num_heads],
        dim=-1,
    )
    xbc = F.silu(_shift_conv(xbc_raw, mixer.conv_weight, conv_tail, seq_len, cfg.conv_kernel) + mixer.conv_bias)
    new_conv_tail = torch.cat([conv_tail, xbc_raw], dim=1)[:, seq_len:, :]

    xs, b, c = torch.split(xbc, [mixer.inner, mixer.bc_width, mixer.bc_width], dim=-1)
    dt = F.softplus(dt + mixer.dt_bias)
    log_decay = dt * (-torch.exp(mixer.a_log))  # [1, T, H]

    repeat = mixer.num_heads // cfg.num_groups
    b = b.reshape(1, seq_len, cfg.num_groups, 1, cfg.state_size).expand(
        1, seq_len, cfg.num_groups, repeat, cfg.state_size
    ).reshape(1, seq_len, mixer.num_heads, cfg.state_size)
    c = c.reshape(1, seq_len, cfg.num_groups, 1, cfg.state_size).expand(
        1, seq_len, cfg.num_groups, repeat, cfg.state_size
    ).reshape(1, seq_len, mixer.num_heads, cfg.state_size)
    xs = xs.reshape(1, seq_len, mixer.num_heads, cfg.head_dim)
    x_dt = xs * dt.unsqueeze(-1)  # [1, T, H, P]

    ys = []
    cur_ssm = ssm
    for t in range(seq_len):
        decay = torch.exp(log_decay[:, t, :]).unsqueeze(-1).unsqueeze(-1)  # [1, H, 1, 1]
        cur_ssm = cur_ssm * decay + x_dt[:, t, :, :].unsqueeze(-1) * b[:, t, :, :].unsqueeze(-2)
        y_t = torch.matmul(cur_ssm, c[:, t, :, :].unsqueeze(-1)).squeeze(-1)  # [1, H, P]
        ys.append(y_t.unsqueeze(1))
    y = torch.cat(ys, dim=1)  # [1, T, H, P]

    y = y + xs * mixer.d_skip.unsqueeze(0).unsqueeze(0).unsqueeze(-1)
    y = y.reshape(1, seq_len, mixer.inner) * F.silu(z)
    group_w = mixer.inner // cfg.num_groups
    y = y.reshape(1, seq_len, cfg.num_groups, group_w)
    y = _rms_norm(y, None, mixer.eps).reshape(1, seq_len, mixer.inner)
    mixed = mixer.out_proj(y * mixer.norm)

    h = x + mixed
    mn = _rms_norm(h, block.mlp_norm.weight, block.mlp_norm.eps)
    gate, up = torch.chunk(block.mlp.w13(mn), 2, dim=-1)
    h = h + block.mlp.w2(F.silu(gate) * up)
    return h, new_conv_tail, cur_ssm


class SavaStreamingStep(torch.nn.Module):
    """Exportable fixed-step streaming wrapper for Inworld SAVA.

    Inputs:
      - pcm: [1, num_frames * 640] float32 mono 16 kHz samples in [-1, 1]
      - 16 flat state tensors (STATE_NAMES)

    Outputs:
      - speech_prob: [1, num_frames] float32 (lookahead-lagged speech probability)
      - turn_prob:   [1, num_frames, 4] float32 (horizon 0..3 end-of-turn probabilities)
      - 16 updated state tensors (same order as STATE_NAMES)
    """

    def __init__(self, model: sava_model_lib.SavaModel, num_frames: int = 1):
        super().__init__()
        self.model = model
        self.num_frames = num_frames
        self.cfg = model.cfg

        self.register_buffer("dft_basis", sava_mel.dft_basis().contiguous())
        self.register_buffer("mel_bank", sava_mel.mel_filterbank().T.contiguous())
        self.register_buffer(
            "trunk_attn_freqs",
            sava_modules.rope_frequencies(
                self.cfg.attention.head_dim, self.cfg.attention.rope_theta, torch.device("cpu")
            ),
        )
        self.register_buffer(
            "vad_attn_freqs",
            sava_modules.rope_frequencies(
                self.cfg.vad_branch.attention.head_dim,
                self.cfg.vad_branch.attention.rope_theta,
                torch.device("cpu"),
            ),
        )
        self.register_buffer(
            "turn_attn_freqs",
            sava_modules.rope_frequencies(
                self.cfg.turn_branch.attention.head_dim,
                self.cfg.turn_branch.attention.rope_theta,
                torch.device("cpu"),
            ),
        )

    def forward(
        self,
        pcm: torch.Tensor,
        frontend: torch.Tensor,
        mixer_tail: torch.Tensor,
        mamba0_conv: torch.Tensor,
        mamba0_ssm: torch.Tensor,
        mamba1_conv: torch.Tensor,
        mamba1_ssm: torch.Tensor,
        mamba2_conv: torch.Tensor,
        mamba2_ssm: torch.Tensor,
        attn_k: torch.Tensor,
        attn_v: torch.Tensor,
        vad_k: torch.Tensor,
        vad_v: torch.Tensor,
        turn_k: torch.Tensor,
        turn_v: torch.Tensor,
        prev_speech: torch.Tensor,
        frame_offset: torch.Tensor,
    ):
        T = self.num_frames
        # 1. Causal log-mel front end (explicit slicing instead of aten::unfold)
        joined_pcm = torch.cat([frontend, pcm], dim=1)  # [1, 240 + T * 640]
        n_hops = T * sava_cfg.MEL_HOPS_PER_FRAME
        windows = torch.stack(
            [
                joined_pcm[:, i * sava_cfg.MEL_HOP : i * sava_cfg.MEL_HOP + sava_cfg.MEL_FFT]
                for i in range(n_hops)
            ],
            dim=1,
        )  # [1, 4*T, 400]
        spec = torch.matmul(windows, self.dft_basis)  # [1, 4*T, 402]
        real, imag = torch.chunk(spec, 2, dim=-1)
        power = real * real + imag * imag
        mel_power = torch.matmul(power, self.mel_bank).clamp_min(1e-10)
        log_mel = (torch.log10(mel_power) + 4.0) / 4.0
        mel_features = log_mel.reshape(1, T, sava_cfg.MEL_HOPS_PER_FRAME * sava_cfg.MEL_BINS)
        new_frontend = joined_pcm[:, -sava_mel.CONTEXT :]

        # 2. Frame mixer (mel + log RMS energy, 2-frame causal context)
        frames = pcm.reshape(1, T, sava_cfg.FRAME_SAMPLES)
        rms = frames.pow(2).mean(dim=-1, keepdim=True).sqrt()
        log_energy = torch.log(rms.clamp_min(self.cfg.log_energy_floor))
        rows = torch.cat([mel_features, log_energy], dim=-1)  # [1, T, 513]

        mixer_joined = torch.cat([mixer_tail, rows], dim=1)  # [1, 1 + T, 513]
        stacked = torch.cat([mixer_joined[:, 0:T, :], mixer_joined[:, 1 : 1 + T, :]], dim=-1)
        hidden = _rms_norm(
            self.model.mixer.projection(stacked),
            self.model.mixer.norm.weight,
            self.model.mixer.norm.eps,
        )
        new_mixer_tail = mixer_joined[:, T : T + 1, :]

        # 3. Trunk: 3 Mamba-2 blocks + 1 sliding-window Attention block
        hidden, new_m0_conv, new_m0_ssm = _mamba_step(
            self.model.trunk[0], hidden, mamba0_conv, mamba0_ssm, T
        )
        hidden, new_m1_conv, new_m1_ssm = _mamba_step(
            self.model.trunk[1], hidden, mamba1_conv, mamba1_ssm, T
        )
        hidden, new_m2_conv, new_m2_ssm = _mamba_step(
            self.model.trunk[2], hidden, mamba2_conv, mamba2_ssm, T
        )
        hidden, new_attn_k, new_attn_v = _attention_step(
            self.model.trunk[3], hidden, attn_k, attn_v, frame_offset, self.trunk_attn_freqs, T
        )
        hidden = _rms_norm(hidden, self.model.final_norm.weight, self.model.final_norm.eps)

        # 4. VAD branch
        vad_in = self.model.vad_branch.down(
            _rms_norm(hidden, self.model.vad_norm.weight, self.model.vad_norm.eps)
        )
        vad_h, new_vad_k, new_vad_v = _attention_step(
            self.model.vad_branch.block, vad_in, vad_k, vad_v, frame_offset, self.vad_attn_freqs, T
        )
        vad_feat = _rms_norm(
            vad_h, self.model.vad_branch.out_norm.weight, self.model.vad_branch.out_norm.eps
        )
        speech_on_time_logits = self.model.vad_branch.readout(vad_feat).squeeze(-1)  # [1, T]
        lookahead_logits = self.model.vad_la_readout(vad_feat).squeeze(-1)  # [1, T]

        early = (
            frame_offset.float() + torch.arange(T, dtype=torch.float32, device=pcm.device)
        ) < float(self.cfg.lookahead_frames)
        lookahead_logits = torch.where(
            early.unsqueeze(0),
            torch.full_like(lookahead_logits, sava_model_lib.NO_SPEECH_LOGIT),
            lookahead_logits,
        )
        speech_prob = torch.sigmoid(lookahead_logits)
        on_time_signal = torch.sigmoid(speech_on_time_logits)

        # 5. Turn branch (conditioned frame-by-frame on previous frame's on-time speech prob)
        turn_normed = _rms_norm(hidden, self.model.turn_norm.weight, self.model.turn_norm.eps)
        cur_prev = prev_speech
        cur_tk = turn_k
        cur_tv = turn_v
        turn_outs = []
        for t in range(T):
            vad_emb = self.model.vad_embed(cur_prev.reshape(1, 1, 1))
            t_in = self.model.turn_branch.down(torch.cat([turn_normed[:, t : t + 1, :], vad_emb], dim=-1))
            t_h, cur_tk, cur_tv = _attention_step(
                self.model.turn_branch.block,
                t_in,
                cur_tk,
                cur_tv,
                frame_offset + t,
                self.turn_attn_freqs,
                1,
            )
            t_feat = _rms_norm(
                t_h, self.model.turn_branch.out_norm.weight, self.model.turn_branch.out_norm.eps
            )
            turn_outs.append(self.model.turn_branch.readout(t_feat))
            cur_prev = on_time_signal[:, t]

        turn_logits = torch.cat(turn_outs, dim=1)  # [1, T, 4]
        turn_prob = torch.sigmoid(turn_logits)
        next_frame_offset = frame_offset + T

        return (
            speech_prob,
            turn_prob,
            new_frontend,
            new_mixer_tail,
            new_m0_conv,
            new_m0_ssm,
            new_m1_conv,
            new_m1_ssm,
            new_m2_conv,
            new_m2_ssm,
            new_attn_k,
            new_attn_v,
            new_vad_k,
            new_vad_v,
            cur_tk,
            cur_tv,
            cur_prev,
            next_frame_offset,
        )


def make_zero_state() -> tuple[torch.Tensor, ...]:
    return (
        torch.zeros(1, 240, dtype=torch.float32),               # frontend
        torch.zeros(1, 1, 513, dtype=torch.float32),            # mixer_tail
        torch.zeros(1, 3, 1280, dtype=torch.float32),           # mamba0_conv
        torch.zeros(1, 16, 64, 128, dtype=torch.float32),       # mamba0_ssm
        torch.zeros(1, 3, 1280, dtype=torch.float32),           # mamba1_conv
        torch.zeros(1, 16, 64, 128, dtype=torch.float32),       # mamba1_ssm
        torch.zeros(1, 3, 1280, dtype=torch.float32),           # mamba2_conv
        torch.zeros(1, 16, 64, 128, dtype=torch.float32),       # mamba2_ssm
        torch.zeros(1, 512, 2, 64, dtype=torch.float32),        # attn_k
        torch.zeros(1, 512, 2, 64, dtype=torch.float32),        # attn_v
        torch.zeros(1, 512, 2, 64, dtype=torch.float32),        # vad_k
        torch.zeros(1, 512, 2, 64, dtype=torch.float32),        # vad_v
        torch.zeros(1, 512, 2, 64, dtype=torch.float32),        # turn_k
        torch.zeros(1, 512, 2, 64, dtype=torch.float32),        # turn_v
        torch.zeros(1, dtype=torch.float32),                    # prev_speech
        torch.zeros(1, dtype=torch.int32),                      # frame_offset
    )


def dir_size_bytes(path: Path) -> int:
    if path.is_file():
        return path.stat().st_size
    return sum(p.stat().st_size for p in path.rglob("*") if p.is_file())


def verify_wrapper_matches_pytorch(base_model: sava_model_lib.SavaModel, wrapper: SavaStreamingStep) -> float:
    rng = np.random.default_rng(42)
    wav = (rng.standard_normal(16000 * 2) * 0.1).astype(np.float32)  # 2.0 s = 50 frames
    sess = sava.Session(base_model)
    ref_turns = []
    step_samples = wrapper.num_frames * sava_cfg.FRAME_SAMPLES
    for pos in range(0, len(wav) - (len(wav) % step_samples), step_samples):
        out = sess.push(wav[pos : pos + step_samples])
        ref_turns.append(out.turns)
    ref = np.concatenate(ref_turns, axis=0)

    state = make_zero_state()
    got_turns = []
    with torch.no_grad():
        for pos in range(0, len(wav) - (len(wav) % step_samples), step_samples):
            pcm = torch.from_numpy(wav[pos : pos + step_samples]).unsqueeze(0)
            res = wrapper(pcm, *state)
            got_turns.append(res[1][0].numpy())
            state = res[2:]
    got = np.concatenate(got_turns, axis=0)
    max_diff = float(np.max(np.abs(ref - got)))
    print(f"[sanity] Wrapper vs sava.Session max |turn_prob diff| over 2s audio: {max_diff:.2e}")
    assert max_diff < 1e-4, f"Wrapper mismatch too large: {max_diff}"
    return max_diff


def export_onnx(wrapper: SavaStreamingStep, out_dir: Path, tag: str) -> dict:
    input_names = ["pcm"] + list(STATE_NAMES)
    output_names = ["speech_prob", "turn_prob"] + [f"next_{n}" for n in STATE_NAMES]
    example_pcm = torch.zeros(1, wrapper.num_frames * sava_cfg.FRAME_SAMPLES, dtype=torch.float32)
    example_inputs = (example_pcm, *make_zero_state())

    fp32_path = out_dir / f"sava_{tag}_fp32.onnx"
    t0 = time.perf_counter()
    torch.onnx.export(
        wrapper,
        example_inputs,
        str(fp32_path),
        input_names=input_names,
        output_names=output_names,
        opset_version=18,
        do_constant_folding=True,
        dynamo=False,
    )
    # Consolidate external data if any, or verify self-contained
    onnx.checker.check_model(str(fp32_path))
    dt = time.perf_counter() - t0
    fp32_bytes = dir_size_bytes(fp32_path)
    data_file = Path(str(fp32_path) + ".data")
    if data_file.exists():
        fp32_bytes += data_file.stat().st_size
    print(f"[onnx] Exported {fp32_path.name}: {fp32_bytes / 1e6:.2f} MB in {dt:.1f}s")

    # Weight-only per-channel symmetric int8 ONNX (DequantizeLinear -> fp32 MatMul).
    # Keeps activations, DFT/mel bases, attention, SSM, and small heads in fp32
    # (dynamic activation int8 collapses Mamba-2/SwiGLU to ~0.50 AUC).
    from onnx import TensorProto, helper, numpy_helper

    onnx_model = onnx.load(str(fp32_path))
    init_map = {init.name: init for init in onnx_model.graph.initializer}
    quantized_inits: set[str] = set()
    new_inits = []
    dq_nodes = []

    for node in onnx_model.graph.node:
        if node.op_type != "MatMul" or len(node.input) < 2:
            continue
        w_name = node.input[1]
        if w_name in ("dft_basis", "mel_bank") or w_name not in init_map:
            continue
        w_init = init_map[w_name]
        w_arr = numpy_helper.to_array(w_init)
        if w_arr.ndim != 2 or w_arr.size < 200_000:
            continue
        if w_name not in quantized_inits:
            # w_arr has shape [in_features, out_features]; per-output-channel (axis=1)
            scale = np.maximum(np.max(np.abs(w_arr), axis=0) / 127.0, 1e-8).astype(np.float32)
            q_arr = np.clip(np.round(w_arr / scale[None, :]), -127, 127).astype(np.int8)
            q_name = f"{w_name}_int8"
            s_name = f"{w_name}_scale"
            new_inits.append(numpy_helper.from_array(q_arr, name=q_name))
            new_inits.append(numpy_helper.from_array(scale, name=s_name))
            dq_nodes.append(
                helper.make_node(
                    "DequantizeLinear",
                    inputs=[q_name, s_name],
                    outputs=[w_name],
                    name=f"Dequant_{w_name}",
                    axis=1,
                )
            )
            quantized_inits.add(w_name)

    # Replace quantized fp32 initializers with int8 + scale, prepend DequantizeLinear nodes
    kept_inits = [init for init in onnx_model.graph.initializer if init.name not in quantized_inits]
    del onnx_model.graph.initializer[:]
    onnx_model.graph.initializer.extend(kept_inits + new_inits)
    existing_nodes = list(onnx_model.graph.node)
    del onnx_model.graph.node[:]
    onnx_model.graph.node.extend(dq_nodes + existing_nodes)

    int8_path = out_dir / f"sava_{tag}_int8.onnx"
    t1 = time.perf_counter()
    onnx.save(onnx_model, str(int8_path))
    onnx.checker.check_model(str(int8_path))
    dt_q = time.perf_counter() - t1
    int8_bytes = dir_size_bytes(int8_path)
    print(
        f"[onnx] Weight-only int8 {int8_path.name} ({len(quantized_inits)} weight tensors): "
        f"{int8_bytes / 1e6:.2f} MB in {dt_q:.1f}s"
    )

    return {
        "onnx_fp32": {"path": str(fp32_path), "size_mb": round(fp32_bytes / 1e6, 2)},
        "onnx_int8": {"path": str(int8_path), "size_mb": round(int8_bytes / 1e6, 2)},
    }


def export_coreml(wrapper: SavaStreamingStep, out_dir: Path, tag: str) -> dict:
    example_pcm = torch.zeros(1, wrapper.num_frames * sava_cfg.FRAME_SAMPLES, dtype=torch.float32)
    example_inputs = (example_pcm, *make_zero_state())

    t0 = time.perf_counter()
    with torch.no_grad():
        traced = torch.jit.trace(wrapper, example_inputs, strict=False)

    ct_inputs = [
        ct.TensorType(name="pcm", shape=example_pcm.shape, dtype=np.float32),
    ]
    for name, tensor in zip(STATE_NAMES, example_inputs[1:], strict=True):
        np_dtype = np.int32 if tensor.dtype == torch.int32 else np.float32
        ct_inputs.append(ct.TensorType(name=name, shape=tuple(tensor.shape), dtype=np_dtype))

    ct_outputs = [
        ct.TensorType(name="speech_prob", dtype=np.float32),
        ct.TensorType(name="turn_prob", dtype=np.float32),
    ]
    for name, tensor in zip(STATE_NAMES, example_inputs[1:], strict=True):
        np_dtype = np.int32 if tensor.dtype == torch.int32 else np.float32
        ct_outputs.append(ct.TensorType(name=f"next_{name}", dtype=np_dtype))

    ml_fp16 = ct.convert(
        traced,
        convert_to="mlprogram",
        inputs=ct_inputs,
        outputs=ct_outputs,
        minimum_deployment_target=ct.target.macOS15,
        compute_precision=ct.precision.FLOAT16,
    )
    ml_fp16.author = "Inworld AI (exported for Morse)"
    ml_fp16.license = "Apache-2.0 (see LICENSE and NOTICE)"
    ml_fp16.short_description = (
        f"Inworld SAVA streaming VAD + end-of-turn model ({wrapper.num_frames * 40} ms step, fp16)"
    )

    fp16_path = out_dir / f"sava_{tag}_fp16.mlpackage"
    if fp16_path.exists():
        shutil.rmtree(fp16_path)
    ml_fp16.save(str(fp16_path))
    dt = time.perf_counter() - t0
    fp16_bytes = dir_size_bytes(fp16_path)
    print(f"[coreml] Exported {fp16_path.name}: {fp16_bytes / 1e6:.2f} MB in {dt:.1f}s")

    # Weight-only int8 linear quantization on large linear layers (>= 200k params);
    # leaves DFT basis (160.8k), mel filterbank (25.7k), and readout heads in exact fp16.
    t1 = time.perf_counter()
    op_config = cto.coreml.OpLinearQuantizerConfig(
        mode="linear_symmetric",
        dtype="int8",
        granularity="per_channel",
        weight_threshold=200_000,
    )
    q_config = cto.coreml.OptimizationConfig(global_config=op_config)
    ml_int8 = cto.coreml.linear_quantize_weights(ml_fp16, config=q_config)
    ml_int8.short_description = (
        f"Inworld SAVA streaming VAD + end-of-turn model ({wrapper.num_frames * 40} ms step, int8 weights)"
    )

    int8_path = out_dir / f"sava_{tag}_int8.mlpackage"
    if int8_path.exists():
        shutil.rmtree(int8_path)
    ml_int8.save(str(int8_path))
    dt_q = time.perf_counter() - t1
    int8_bytes = dir_size_bytes(int8_path)
    print(f"[coreml] Quantized {int8_path.name}: {int8_bytes / 1e6:.2f} MB in {dt_q:.1f}s")

    return {
        "coreml_fp16": {"path": str(fp16_path), "size_mb": round(fp16_bytes / 1e6, 2)},
        "coreml_int8": {"path": str(int8_path), "size_mb": round(int8_bytes / 1e6, 2)},
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--frames", type=int, default=4, choices=[1, 4], help="Frames per step (1=40ms, 4=160ms)")
    parser.add_argument("--out-dir", type=Path, default=Path(__file__).parent / "artifacts")
    parser.add_argument("--skip-coreml", action="store_true")
    parser.add_argument("--skip-onnx", action="store_true")
    args = parser.parse_args()

    args.out_dir.mkdir(parents=True, exist_ok=True)
    tag = f"{args.frames * 40}ms"

    print(f"Loading Inworld SAVA (inworld/sava) in fp32 for {tag} ({args.frames} frame) export...")
    base_model = sava.load("inworld/sava", device="cpu").float().eval()
    wrapper = SavaStreamingStep(base_model, num_frames=args.frames).eval()
    max_diff = verify_wrapper_matches_pytorch(base_model, wrapper)

    meta = {
        "repo": "inworld/sava",
        "num_frames": args.frames,
        "step_ms": args.frames * 40,
        "step_samples": args.frames * sava_cfg.FRAME_SAMPLES,
        "sample_rate": sava_cfg.SAMPLE_RATE,
        "wrapper_max_diff": max_diff,
        "artifacts": {},
    }
    if not args.skip_onnx:
        meta["artifacts"].update(export_onnx(wrapper, args.out_dir, tag))
    if not args.skip_coreml:
        meta["artifacts"].update(export_coreml(wrapper, args.out_dir, tag))

    meta_path = args.out_dir / f"export_meta_{tag}.json"
    meta_path.write_text(json.dumps(meta, indent=2) + "\n")
    print(f"Wrote {meta_path}")


if __name__ == "__main__":
    main()
