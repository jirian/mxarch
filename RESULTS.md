# Results summary (working notes for the poster and final report)

State as of 2026-11-20, all experiments complete. Each number names the file it
comes from; run outputs are archived in `results/`.

## 1. Accuracy: flattening penalty (H1)

Protocol: status-report Wikipedia text, MX9 conversion rounding nearest,
dequantized backend, FP32 between GEMMs unless noted. Delta_PPL is flattened vs
non-flattened (hierarchical) MX9, paired bootstrap 95% CI over windows
(2,000 resamples). Source: `rtl/analysis/grid_summary.tsv`
(`emulator/scripts/grid_summary.py` over cluster runs `grid-gpt2-5006342`,
`grid-qwen3-5006343`).

| Model (ctx) | Activations | Flatten: nearest | Flatten: trunc |
|---|---|---|---|
| GPT-2 S (1k) | FP32 | +3.72 [3.40, 4.08] | +3.71 [3.39, 4.00] |
| GPT-2 S (1k) | MX9 | +3.76 [3.27, 4.25] | +3.83 [3.37, 4.27] |
| GPT-2 M (1k) | FP32 | +3.32 [3.01, 3.66] | +3.41 [3.14, 3.69] |
| GPT-2 M (1k) | MX9 | +3.69 [3.18, 4.20] | +3.66 [3.24, 4.09] |
| GPT-2 L (1k) | FP32 | +0.12 [0.06, 0.18] | +0.08 [0.02, 0.13] |
| GPT-2 L (1k) | MX9 | +0.13 [0.03, 0.23] | -0.04 [-0.12, 0.04] |
| GPT-2 XL (1k) | FP32 | +0.14 [0.09, 0.19] | -0.03 [-0.08, 0.01] |
| GPT-2 XL (1k) | MX9 | +0.19 [0.12, 0.26] | -0.00 [-0.08, 0.07] |
| Qwen3-8B (2k) | FP32 | +1.10 [0.93, 1.27] | **-0.64 [-0.79, -0.51]** |
| Qwen3-8B (2k) | MX9 | +1.22 [1.01, 1.44] | **-0.70 [-0.88, -0.55]** |

- The nearest/FP32 column reproduces the submitted status report exactly.
- Backend check (Figure 8 vs dequantized): GPT-2 S +3.75 vs +3.83 (CIs
  overlap); Qwen3-8B, 4 windows, -0.59 vs -0.52. The backend does not matter.
- Activation policy (FP32 vs MX9 storage at non-GEMM boundaries) moves the
  penalty by at most 0.4 points.
- Qwen3-8B FP32 perplexity on the same 64 windows is 9.999; hierarchical MX9
  9.974 (-0.25%, open question N2); flattened nearest 10.084 (+0.85% vs FP32);
  flattened trunc 9.910 (-0.89% vs FP32). Truncation moves perplexity further
  from FP32, downward: a bias, not higher fidelity.
- N2, native BF16 reference (`bf16-ref-5123695`, `emulator/scripts/bf16_compare.py`,
  paired on the same windows / questions; float32 path re-checked bit-exact on
  4 windows): BF16 perplexity 10.010 Wikipedia / 9.628 WikiText-2, +0.11%
  [+0.08, +0.14] / +0.08% [+0.05, +0.12] vs FP32. Non-flattened MX9 is below
  both: -0.36% [-0.45, -0.26] / -0.24% [-0.30, -0.18] vs BF16. Task accuracy
  MX9 vs BF16: ARC -0.17 / -0.09 points (acc / norm), HellaSwag +0.00 / +0.20,
  all CIs contain 0; BF16 vs FP32 ARC acc -0.51 [-1.02, -0.09]. So MX9's lower
  perplexity is not an FP32 artifact and is not matched by task accuracy:
  the same perplexity-only effect as truncation.

Real operand statistics (Qwen3-8B, layers 0/17/35 and LM head, one 512-token
window; `rtl/vectors/power_vectors_stats.json`): 69-82% of activation pairs
and 67-70% of weight pairs use the finer microexponent, so flattening drops a
bit from most pairs.

The rounding flip holds beyond the grid (same settings):

| Run | Flatten: nearest | Flatten: trunc |
|---|---|---|
| Qwen3-8B 8k, Wikipedia (16 windows) | +1.26 [1.09, 1.42] | -0.74 [-0.93, -0.59] |
| Qwen3-8B 2k, WikiText-2 (64 windows) | +1.29 [1.13, 1.44] | -0.83 [-0.95, -0.71] |
| Qwen3-30B-A3B 2k, Wikipedia (16 windows) | +2.50 [2.10, 2.93] | -1.46 [-1.76, -1.16] |

WikiText-2 perplexities: FP32 9.620, hierarchical 9.606, flattened nearest
9.729, flattened trunc 9.526. Sources: `eval-rounding-5008194`,
`moe-rounding-5008245`, `qwen3-8k-trunc-5008246`.

### All four flattening roundings, and windows over the whole text (2026-12-09)

Jobs `floor-even-5242417`, `spread-qwen3-5242452`, `spread-gpt2-5242453`,
`spread-moe-5242454` (emulator `d9ed979` = 4aae500 + floor flattening +
`--spread-windows`). Settings as in the grid (conversion nearest, FP32
activations, dequantized backend). floor = two's-complement arithmetic shift
(toward minus infinity); even = round half to even. "Spread": the same number
of windows spaced evenly over the whole 150-article text instead of taken from
its start (which covered only 4-14 articles).

**Why the rounding matters so much: every rounding event is a tie.** A pair
with mu = 1 halves its codes; an odd code becomes exactly k + 1/2. So the
"rounding" is purely tie-breaking: nearest (ties away from zero) inflates every
such magnitude by 1/2, trunc shrinks it by 1/2, floor moves it down by 1/2
(toward minus infinity), and even rounds half of the ties each way, without
bias.

Delta_PPL vs hierarchical MX9, % [95% CI]:

| Run | nearest | trunc | floor | even |
|---|---|---|---|---|
| Qwen3-8B Wikipedia, start (64x2k) | +1.10 [0.93, 1.27] | -0.64 [-0.79, -0.51] | -0.46 [-0.60, -0.33] | **-0.04 [-0.18, +0.12]** |
| Qwen3-8B Wikipedia, spread (64x2k) | +1.54 [1.24, 1.89] | -0.75 [-0.89, -0.59] | -0.26 [-0.44, -0.06] | **+0.09 [-0.09, +0.29]** |
| Qwen3-8B WikiText-2 (64x2k) | +1.29 [1.13, 1.44] | -0.83 [-0.95, -0.71] | -0.49 [-0.62, -0.36] | -0.29 [-0.40, -0.18] |
| Qwen3-30B-A3B, spread (32x2k) | +2.55 [2.16, 2.95] | -1.29 [-1.88, -0.60] | | |
| GPT-2 S, start (64x1k) | +3.72 | +3.71 | +2.79 [2.49, 3.08] | +3.32 [3.07, 3.55] |
| GPT-2 S, spread | +3.52 [3.17, 3.91] | +3.83 [3.48, 4.18] | | |
| GPT-2 M, start | +3.32 | +3.41 | +3.36 [3.07, 3.64] | +4.60 [4.21, 5.03] |
| GPT-2 M, spread | +3.04 [2.75, 3.36] | +3.19 [2.87, 3.49] | | |
| GPT-2 L, start | +0.12 | +0.08 | +0.06 [0.01, 0.12] | +0.05 [0.00, 0.10] |
| GPT-2 L, spread | +0.16 [0.09, 0.25] | +0.01 [-0.05, 0.07] | | |
| GPT-2 XL, start | +0.14 | -0.03 | -0.02 [-0.07, 0.03] | +0.06 [0.02, 0.10] |
| GPT-2 XL, spread | +0.24 [0.17, 0.31] | -0.10 [-0.16, -0.04] | | |

Task accuracy, Qwen3-8B (`floor-even-5242417/mc.json`, points vs hierarchical):

| | ARC acc | ARC acc_norm | HellaSwag acc | HellaSwag acc_norm |
|---|---|---|---|---|
| floor | +0.85 [-0.17, 1.88] | +0.34 [-0.43, 1.19] | +0.5 [-0.1, 1.1] | +0.4 [-0.1, 1.0] |
| even | **+1.11 [0.17, 2.05]** | +0.17 [-0.85, 1.19] | +0.0 [-0.4, 0.4] | +0.1 [-0.7, 1.0] |

- **Round-half-to-even makes flattening (almost) lossless on Qwen3-8B**: within
  the paper's 0.2% on the original windows (-0.04%) and with the whole text
  (+0.09%, CI to +0.29), no task-accuracy loss. Its perplexity also stays at
  hierarchical MX9's instead of dropping below it, i.e. no bias. The paper's
  "within 0.2%" holds for Qwen3 under RNE; nearest (ties away), which we had
  treated as the natural reading, is the worst choice.
- GPT-2 Small/Medium fail under all four roundings (2.8-4.6%), on both window
  sets: their loss is not tie bias. GPT-2 L/XL pass except XL nearest on the
  spread windows (+0.24%, CI above 0.2%).
- Floor sits between trunc and even (-0.26 to -0.49%), no task-accuracy loss.
- Coverage: spreading the windows over all 150 articles changes no sign or
  verdict; Qwen3-8B nearest grows (+1.10 -> +1.54%), the MoE result is
  confirmed (+2.55 / -1.29% vs +2.50 / -1.46%).
- Perplexities, Qwen3-8B spread: FP32 9.283, hierarchical 9.270, nearest
  9.413, trunc 9.201; start windows: even 9.970, floor 9.928 (hierarchical 9.974).

**Cost of a round-half-to-even Avant-Garde.** With RNE the correct choice, (c')
should be priced against an RNE Operand Transformer. Logic area per block
transformer at 2.5 ns: two's complement trunc 862.6, nearest 841.6, even 862.6
um^2 (all in results_tc.tsv); sign-magnitude trunc 385.2 (a pure shift),
nearest 717.4, even 734.4 (`reg_ot_flat8_sm_even`, added 2026-12-09, exhaustively
checked over all 128 magnitudes). The transformers are small next to 64 lanes,
so (c')'s tensor-core area over (a) barely moves: two's complement +5.4% for
every rounding; sign-magnitude +17.9% (trunc) -> +16.8% (even).

### More models: Qwen3 0.6B-14B, Falcon3-7B, MoE floor/even (2026-12-09)

Runs `sizes-qwen3-5245986`, `qwen3-14b-5245987`, `falcon3-5245989`,
`moe-even-floor-5245988`, `act-mx9-5246018`; FP32 activations unless noted,
Wikipedia, context 2048, windows spread over the text (64; MoE 32). Flattened
vs hierarchical perplexity, %, [95% window bootstrap]:

| Model | nearest | trunc | floor | even |
|---|---|---|---|---|
| Qwen3-0.6B | +2.60 | -0.11 [-0.32, 0.11] | +0.66 | +1.80 |
| Qwen3-1.7B | +4.72 | -3.05 | -0.48 | +1.01 |
| Qwen3-4B | +1.71 | -0.97 | +0.70 | -0.05 [-0.24, 0.14] |
| Qwen3-8B | +1.54 | -0.75 | -0.26 | +0.09 [-0.09, 0.29] |
| Qwen3-14B | +1.16 | -0.53 | +0.11 [-0.01, 0.24] | +0.30 [0.19, 0.43] |
| Qwen3-30B-A3B (MoE) | +2.55 | -1.29 | -0.02 [-0.22, 0.15] | -0.72 |
| Falcon3-7B-Base | +0.50 | +0.11 | +1.18 | +0.15 [0.11, 0.20] |
| Qwen3-8B, MX9 activations (grid windows) | - | - | -0.46 | -0.09 [-0.27, 0.10] |

Hierarchical perplexities: 18.983, 15.420, 12.644, 9.270, 7.776, 7.997, 6.745, 10.087.

- **No rounding is safe on every model.** Even is within 0.2% on 4B, 8B and
  Falcon3 but +1.0-1.8% on 0.6B/1.7B, +0.30% on 14B and -0.72% on the MoE;
  floor is the worst choice on Falcon3 (+1.18%) and near-exact on 14B/MoE;
  trunc moves 1.7B by -3%. Negative values are deviations from exact MX9, not
  gains. The safe rounding depends on the model, so the paper's single "within
  0.2%" does not generalize, and an exact design ((c')) removes the choice.
- Nearest (ties away) is above 0.2% on every model except Falcon3 (+0.50%, still above).
- MX9 activations do not change the Qwen3-8B floor/even picture.

Task accuracy (`mc-models-5246019` 0.6B/1.7B, `mc-models-5248043` 4B,
`mc-models-5248044` Falcon3; ARC-Challenge 1172, HellaSwag 1000; points vs
hierarchical, paired bootstrap 95%). Bold: interval excludes zero.

| Model | rule | ARC acc | ARC norm | HS acc | HS norm |
|---|---|---|---|---|---|
| Qwen3-0.6B | nearest | -0.09 [-1.45, 1.37] | -0.09 [-1.54, 1.45] | -0.80 [-1.70, 0.10] | **-1.50 [-2.70, -0.40]** |
| | even | +0.85 [-0.51, 2.22] | +0.51 [-0.68, 1.79] | -0.80 [-1.70, 0.10] | -1.00 [-2.20, 0.20] |
| Qwen3-1.7B | nearest | -0.43 [-1.79, 0.94] | -1.28 [-2.73, 0.17] | -0.70 [-1.60, 0.10] | **-1.30 [-2.50, -0.10]** |
| | even | +0.68 [-0.77, 2.13] | +0.09 [-1.37, 1.45] | -0.40 [-1.30, 0.40] | +0.30 [-0.60, 1.30] |
| Qwen3-4B | nearest | -0.77 [-1.79, 0.26] | +0.17 [-0.77, 1.11] | -0.30 [-1.00, 0.40] | **-1.10 [-1.90, -0.30]** |
| | even | +0.60 [-0.60, 1.79] | +0.34 [-0.68, 1.37] | -0.60 [-1.40, 0.20] | -0.30 [-1.10, 0.50] |
| Falcon3-7B | nearest | **-1.02 [-1.79, -0.26]** | **-1.11 [-2.05, -0.26]** | **-1.00 [-1.90, -0.20]** | -0.60 [-1.30, 0.10] |
| | even | +0.26 [-0.68, 1.19] | -0.60 [-1.28, 0.09] | -0.20 [-0.70, 0.30] | +0.20 [-0.40, 0.80] |

Hierarchical (ARC acc/norm, HS acc/norm): 0.6B 30.1/33.8, 37.3/48.2; 1.7B
39.8/43.0, 45.7/61.5; 4B 50.8/53.8, 52.4/69.9; Falcon3 51.2/55.8, 56.5/77.5.

- **Nearest loses about 1 point on every model** (HellaSwag norm on all three
  small Qwen3, ARC and HellaSwag on Falcon3; 0.7 HellaSwag on Qwen3-8B).
- **Even shows no detectable task loss on any of the five models** (0.6B-8B,
  Falcon3), although its perplexity moves +1.0-1.8% on 0.6B/1.7B. So the
  perplexity claim (no rule within 0.2% everywhere) stands, but on task
  accuracy RNE is a credible fix for Avant-Garde; (c')'s case is exactness
  (no rule to validate per model, perplexity unchanged), not rescued accuracy.

### Article-level bootstrap (`emulator/scripts/article_bootstrap.py`, `results/article_bootstrap.tsv`)

The Wikipedia text (150 articles, rebuilt locally; text and every scored-window
hash match the runs) is cut into windows from its start, so the scored windows
cover only the first articles: GPT-2 64x1024 -> 7 articles (32x1024: 4),
Qwen3-8B 64x2048 and 16x8192 -> 13-14, Qwen3-30B-A3B 16x2048 -> 4 (up to 18
windows per article). Resampling articles (window assigned to the article
holding most of its tokens) instead of windows:

| Run | Delta | window CI | article CI |
|---|---|---|---|
| Qwen3-8B nearest (2k) | +1.10 | [+0.93, +1.27] | [+0.97, +1.26] |
| Qwen3-8B trunc (2k) | -0.64 | [-0.79, -0.51] | [-0.80, -0.54] |
| Qwen3-8B trunc (8k) | -0.74 | [-0.93, -0.59] | [-0.92, -0.59] |
| Qwen3-30B-A3B nearest | +2.50 | [+2.10, +2.93] | [+2.23, +3.30] |
| Qwen3-30B-A3B trunc | -1.46 | [-1.76, -1.16] | [-1.98, -1.34] |
| GPT-2 Medium nearest | +3.32 | [+3.01, +3.66] | [+2.55, +4.27] |
| GPT-2 Large nearest | +0.12 | [+0.06, +0.18] | [+0.05, +0.16] |

No conclusion changes: every interval keeps its sign and side of the 0.2%
threshold; GPT-2 Medium's widens about 2x. With 4-7 clusters the percentile
interval is itself unreliable, so the real limitation is coverage: the
Wikipedia results rest on 4-14 articles. WikiText-2 (Qwen3-8B, separate text)
and the task-accuracy benchmarks are the independent checks.

### Task accuracy (Qwen3-8B, `eval-rounding-5008194`, `mc.json`)

ARC-Challenge test (1172) and HellaSwag validation (1000, seed 0), each
choice scored by log-likelihood, unpadded; difference vs hierarchical MX9 in
points, paired bootstrap over questions (2,000 resamples).

| Config | ARC acc | ARC acc_norm | HellaSwag acc | HellaSwag acc_norm |
|---|---|---|---|---|
| FP32 (absolute) | 55.80 | 56.66 | 56.1 | 76.4 |
| Hierarchical MX9 (absolute) | 55.12 | 56.48 | 56.1 | 76.5 |
| Flattened, nearest | -0.43 [-1.62, +0.68] | +0.17 [-0.77, +1.11] | **-0.70 [-1.30, -0.10]** | -0.50 [-1.20, +0.10] |
| Flattened, trunc | +0.34 [-0.60, +1.37] | **+1.11 [+0.17, +2.13]** | +0.30 [-0.10, +0.80] | +0.50 [-0.20, +1.30] |

Verdict: truncation's perplexity drop does not come with an accuracy loss
(one metric improves, the rest are within noise); round-to-nearest costs a
little on HellaSwag. Truncated flattening is at least as good as exact MX9 on
these tasks.

### H1.1 layer groups on the MoE model (`moe-rounding-5008245`)

One group flattened, everything else hierarchical; 16 windows; ranked on even
windows, validated on odd (`emulator/scripts/moe_groups_summary.py`).

| Group | Nearest: Delta_PPL | Share of full | Trunc: Delta_PPL |
|---|---|---|---|
| Attention products (QK^T, PV) | +1.30 [0.87, 1.75] | 52% | -0.75 [-1.01, -0.50] |
| Attention projections | +1.04 [0.80, 1.34] | 42% | -0.59 [-0.75, -0.42] |
| LM head | +0.56 [0.50, 0.63] | 23% | -0.40 [-0.46, -0.34] |
| Router | +0.09 [-0.12, 0.32] | 4% | +0.09 [-0.06, 0.25] |
| Experts | -0.23 [-0.36, -0.09] | -9% | +0.55 [0.30, 0.85] |
| Sum of groups / full | +2.76 / +2.50 | | -1.09 / -1.46 |

The nearest-rounding ranking (attention products, attention projections, LM
head) is identical on the held-out half. Static policy (flatten experts and
router, 47.4% of per-token GEMM work at 2k context per the model config; keep
attention and LM head), `moe-policy-5012007`:

| Rounding | All 16 windows | Held-out odd windows |
|---|---|---|
| nearest | -0.28 [-0.47, -0.11] | -0.31 [-0.66, +0.01] |
| trunc | +0.60 [0.37, 0.81] | +0.67 [0.45, 0.91] |

Validated for round-to-nearest (no loss); fails under truncation, where the
experts are the group that hurts.

### Accumulator sensitivity (Figure 8 backend, `acc-gpt2-5009655`, `acc-h3-qwen3-5009656`)

| Model | Rounding | fp32 | fp16 | fp32-m14 | bf16 |
|---|---|---|---|---|---|
| GPT-2 S (32 windows) | nearest | +3.69 | +3.64 | +3.56 | +2.53 |
| GPT-2 S | trunc | +3.76 | +3.70 | +3.78 | **+5.27** |
| GPT-2 M | nearest | +3.43 | +3.43 | +3.42 | +3.30 |
| GPT-2 M | trunc | +3.08 | +3.18 | +3.16 | +3.23 |
| Qwen3-8B (8 windows) | trunc | -0.65 | -0.57 | -0.69 | -1.04 |

FP16 and a 14-bit FP32 mantissa leave the flattening penalty unchanged; BF16
accumulation shifts it (GPT-2 S trunc +5.3%). Conclusions hold for
accumulators at least as precise as FP16.

## 2. Hardware cost of lossless flattening (H1.2)

Designs: (a) Avant-Garde flattening (8-bit, lossy) + INT8 dot product;
(b) 9-bit flattened operands + 9x9 dot product (lossless); (c) late shift of
each 8x8 product by 2 - mu_a - mu_b in {0, 1, 2} (lossless); (c') pair-sum
late shift, G. Santantonio's SPT datapath from github.com/Mx-architechts/spt:
both elements of a pair share mu, so add the pair's products first and shift
the sum once (8 shifters instead of 16, adder tree widened only after its
first level; lossless, same value as (c)).

Verification: all units match the emulator's golden values bit for bit on
60,030 synthetic and 6,656 real Qwen3-8B block pairs (RTL in Verilator and
Icarus, synthesized and routed netlists in Verilator); mutation tests confirm
the testbenches catch injected bugs.

Flow: OpenROAD-flow-scripts, Nangate45 (FreePDK45, the paper's node), full
place and route, register-to-register wrappers; logic area excludes I/O
flip-flops, clock tree and taps. Sources: `rtl/syn/orfs/results_tc.tsv`,
`results_sm.tsv`; power `rtl/power/power_real.tsv` (VCD from real Qwen3-8B
operands, routed netlist with extracted parasitics, 2.5 ns).

Per lane, two's complement, 2.5 ns:

| Unit | Logic area (um^2) | Power (mW) | Fastest path (ns) |
|---|---|---|---|
| INT8 dot product | 8,714 | 4.90 | 2.13 |
| (b) 9x9 dot product | 10,643 (+22%) | 5.80 (+18%) | 2.27 |
| (c) late shift | 10,010 (+15%) | 5.78 (+18%) | 2.26 |
| (c') pair-sum late shift | 9,355 (+7%) | 5.20 (+6%) | 2.02 |
| (a) flattening, per operand block | 842-863 | 0.43 | 0.40 |
| (b) widening, per operand block | 449 | 0.26 | 0.27 |

Sign-magnitude (MX9's native element encoding), logic area: lane 7,257
(-17% vs two's-complement INT8), (b) 9,124, (c) 8,951; truncating flattening
385 per block (a pure shift), (c') 8,639. Sign-magnitude power per lane:
3.50 mW (lane), 4.25 (b), 4.91 (c), 4.85 (c'), truncating flattening 0.21 per
block.

Per tensor core (`rtl/analysis/gpu_scaling.py`): 64 lanes (1,024 INT8 MAC/clk)
and 12 block transformers (an m16n8k32 MMA reads 48 blocks over 4 clocks).

| Design | Area vs INT8 TC | Power vs INT8 TC | Share of SM area |
|---|---|---|---|
| (a) Avant-Garde, our minimal transformer | +1.9% | +1.7% | +0.10% |
| (b) 9-bit operands | +23.1% | +19.4% | +1.19% |
| (c) late shift | +15.1% | +18.0% | +0.77% |
| (c') pair-sum late shift | +7.3% | +6.1% | +0.38% |
| (a) Avant-Garde, sign-magnitude | -15.9% | -27.8% | -0.82% |
| (c) late shift, sign-magnitude | +2.7% | +0.2% | +0.14% |
| (c') pair-sum late shift, sign-magnitude | -0.9% | -1.0% | -0.04% |

Same-encoding comparison, the fair one: keeping the bit costs, over (a),

| | two's complement area / power | sign-magnitude area / power |
|---|---|---|
| (c) late shift | +13.0% / +16.0% | +22.1% / +38.7% |
| (c') pair-sum late shift | **+5.4% / +4.4%** | +17.9% / +37.0% |

The pair sum helps little in sign-magnitude because each product still needs
its own sign before the pair add, and the sign-magnitude (a) lane (7-bit
magnitudes) is very cheap. The cross-encoding rows show that a sign-magnitude
lossless tensor core costs about as much as today's two's-complement INT8 one.

(c') results: sweep `ag-orfs-sweep-pair` 5111971 (all 12 runs close timing at
2.5 ns and above), routed netlists bit-exact on the 6,656 real vectors, power
via `rtl/power/gate_sim.sh` + OpenSTA; the (c) power recomputed through the same
path reproduces 5.78 mW exactly.

**Why the spt repository reports parity with Avant-Garde.** Its AG
reconstruction flattens all 32 operands inside every lane (Yosys: +15.5% over
the INT8 lane), whereas a tensor core flattens each operand block once and
broadcasts it (12 transformers per 64 lanes: +1.4%). Against that per-lane AG,
(c') is 6.7% smaller (Yosys), close to spt's -0.8%; its totals also include a
shared output register, request ID and exponent adder, which dilute relative
differences. With shared flattening, keeping the bit costs ~5% (above).

The SM column assumes tensor cores are ~5% of SM area, inferred from the
paper's 3.9% (tensor core) and 1.4% (overall) figures; the paper's own Operand
Transformer is 1.2% of an SM. Not modelled: the per-block scaling unit after
the adder tree (identical in all designs), operand bandwidth (+6.25% for (c),
which keeps 8 mu bits per 128-bit block; +12.5% for (b)).

### Throughput

All designs keep the INT8 tensor core's issue rate: one 16-element dot
product per lane per clock. (b) and (c) lengthen the lane's critical path by
6-7% (2.13 -> 2.26/2.27 ns at the tightest target); (c') does not (2.02 ns). In a pipelined
tensor core this is absorbed by rebalancing or at most one extra pipeline
stage, i.e. MMA latency rises by at most one cycle (IMMA latency measured at
24 cycles, so about 4%), with no change in throughput. Avant-Garde's Operand
Transformer adds two cycles per warp for multi-level formats (paper, section
3.3); design (c) removes that stage, so its operand-to-result latency is at
most Avant-Garde's. Decode GEMMs, which are memory-bound (H2), hide such
latency entirely. Accel-Sim confirms it for prefill too: +1 or +2 cycles of
MMA latency change our kernels' time by under 2% (section 3).

### Pipelined lanes and the H100 clock (45 nm and 7 nm)

The single-stage lanes above run at ~2.1 ns (~470 MHz) in FreePDK45, far from
the H100's 1980 MHz (505 ps). To check the clock claims where they matter, the
INT8 lane, (c') and (a) were split into register stages (`rtl/rtl/pipelined.sv`):
p2 = multiply | adder tree; p3 = multiply | 16 -> 4 | 4 -> 1. Variants: (c')
with its pair add and shift in the tree stage (as designed), (c') with the pair
add moved into the multiplier stage (p2b/p3b), and (a) with truncating
flattening merged into the multiplier stage (the variant without an extra
stage; Avant-Garde instead gives its Operand Transformer stages of its own).
All match their unpipelined references with the expected latency
(`rtl/tb/tb_pipelined.sv`, 200k random + corner vectors, 0 mismatches; an
injected shift bug gives 352,830). Placed and routed in Nangate45 and in ASAP7
(predictive 7 nm, ORFS's default fast-transistor libraries, so absolute ps are
optimistic; compare ratios). Sources: `rtl/syn/orfs/results_pipelined.tsv`,
`results_asap7.tsv`.

Best critical path (fastest over the target sweep), vs INT8 at the same depth:

| Lane | 45 nm, p2 | 45 nm, p3 | 7 nm, p2 | 7 nm, p3 |
|---|---|---|---|---|
| INT8 | 1.10 ns | 0.92 ns | 512 ps | 413 ps |
| (c') pair add + shift in tree stage | 1.25 (+13%) | **0.91 (-1%)** | 620 (+21%) | **438 (+6%)** |
| (c') pair add in multiplier stage | **1.15 (+5%)** | 1.15 (+26%) | **531 (+4%)** | 516 (+25%) |
| (a) flattening in multiplier stage | 1.17 (+6%) | 1.17 (+28%) | 531 (+4%) | 542 (+31%) |

Single stage at 7 nm: INT8 978 ps, (c') 910 ps, truncating flattening alone
205 ps (register to register).

- With 3 stages the multipliers are the critical stage. (c') keeps its extra
  logic out of it and stays at the INT8 clock (+0-6%); (a) cannot, since
  flattening must precede the multiply, so it costs 28-31% clock or one extra
  stage. Moving (c')'s pair add into the multiplier stage costs the same, which
  confirms the cause.
- With 2 stages the tree is the critical stage; each design's best placement
  costs +4-6%, a tie.
- With the fast ASAP7 libraries, 3-stage INT8 (413 ps) and (c') (438 ps)
  would fit the H100's 505 ps period and (a) (542-545 ps) would not; with the
  typical libraries even INT8 is 577 ps (below), so this absolute comparison
  is not usable. Only the ratios to INT8 carry over.
- Area: pipelined, (c')'s logic area over the INT8 lane is +13-16% at both
  nodes (45 nm p3 at 1.0-1.4 ns: 10,497/9,219 and 10,341/9,145; 7 nm p3 at
  500/600 ps: 800/690, 781/675), against +7% unpipelined; the stage registers
  fix the adder tree's structure that synthesis otherwise merges. The
  per-tensor-core figures above use unpipelined lanes, so (c')'s cost in a
  pipelined tensor core may be about twice them. (a)'s area here is not
  comparable: it flattens inside every lane instead of once per block.
- Speed stays a tie: 1-2 cycles of MMA latency cost under 2% in Accel-Sim.
  The 3-stage split is ours, not NVIDIA's pipeline.

**Per-stage delays and other transistor libraries** (`rtl/syn/orfs/sta/`,
`stage_delays.tcl`, results `stage_delays.txt`). OpenSTA on each routed
netlist, worst path into each stage's registers (multiply | 16 -> 4 | 4 -> 1),
best run per design. At 7 nm the same routed netlists (built with the fast
ASAP7 libraries) are re-timed with the typical and slow (hot, low-voltage)
libraries; not re-optimized for them.

| 3 stages | 45 nm | 7 nm fast | 7 nm typical | 7 nm slow |
|---|---|---|---|---|
| INT8 | 0.92 / 0.70 / 0.72 ns | 413 / 359 / 365 ps | 577 / 498 / 501 | 870 / 754 / 751 |
| (c') | 0.91 / 0.88 / 0.80 (-1%) | 422 / 438 / 369 (+6%) | 586 / 611 / 513 (+6%) | 886 / 931 / 777 (+7%) |
| (c') pair add in mult. stage | 1.15 / 0.68 / 0.77 (+26%) | 517 / 475 / 403 (+25%) | 723 / 671 / 562 (+25%) | 1090 / 1024 / 851 (+25%) |
| (a) flatten in mult. stage | 1.17 / 0.76 / 0.71 (+28%) | 542 / 348 / 379 (+31%) | 751 / 484 / 528 (+30%) | 1133 / 732 / 799 (+30%) |

- The ratios to INT8 do not depend on the library: (c') +6-7%, (a) +30-31%.
- Where the extra logic sits: INT8's 3-stage split leaves its tree stages
  12-24% short of the multiplier stage. (c') adds 0.17 ns / 79 ps to the
  16 -> 4 stage, which at 45 nm still fits under the multiplier stage and at
  7 nm exceeds it by 6%; summed over all stages (c') is +8% logic delay
  (7 nm fast: 1,229 vs 1,137 ps), so a split that moves part of the 16 -> 4
  reduction into the last stage would recover most of it. (a) adds its
  flattening to the multiplier stage itself, which has no slack in any lane.
- Absolute fit to the H100's 505 ps holds only with the fast libraries: with
  typical ones the 7 nm INT8 lane is 577 ps. The H100's real INT8 core meets
  1980 MHz at 4 nm, so the argument rests on the ratio to INT8, not on
  ASAP7's absolute delays.

**Break-even.** Hardware-scaled MX9 is 1.66 / 1.54 / 3.24x faster than
software MX9 (qkv16 / o128 / o1024, measured-anchored, above). Even if the
whole kernel slowed with the clock (an upper bound; decode is memory-bound),
the speedup survives a clock loss of up to 40 / 35 / 69%. The worst
(c') cost found is 7% (slow libraries), which leaves 1.55 / 1.44 / 3.03x;
the realistic cost, one extra pipeline stage instead of a slower clock, is
under 2%. Even (a) with flattening in the multiplier stage (31%) would keep a
speedup, which is why Avant-Garde instead adds pipeline cycles.

**How far this evidence goes (assessment, 2026-12-08).** What we claim:
lossless decoding (c') adds logic after the multipliers, where an INT8
pipeline has slack; flattening adds it before them, where it has none. In our
pipelined lanes this costs (c') 6-7% clock and (a) ~30%, the same at two nodes
(planar 45 nm, FinFET 7 nm) and three transistor libraries; the p3b control
shows that the position of the logic, not its amount, decides. The H100 runs
INT8 at 1.98 GHz, so only these ratios carry over to 4 nm.
What we do not claim: that (c') runs at the H100's clock in 4 nm, or that it
is faster than Avant-Garde (it ties; the speedup over software scaling is
hardware scaling's in general). The break-even is a sanity bound, not evidence.
Threats, most important first:
1. The pipeline split is ours. A real tensor core may merge multipliers and
   adder tree into one compressor tree with a single final adder and shares its
   datapath with FP16/BF16/FP8; where it has slack is unknown. The
   before/after-multiplier argument holds for any split (the shift can be
   applied to both carry-save vectors), the exact percentages do not.
2. One P&R run per target, 3 targets per design at 7 nm: run-to-run variation
   of a few percent, so (c')'s -1% vs +6% may partly be noise; (a)'s 30% is not.
3. Typical/slow numbers re-time netlists optimized for the fast libraries.
4. The open flow is weak in absolute terms (470 MHz single-stage lane at 45 nm,
   AG timing repair ran 4.6 h without converging); ratios within one flow only.
Not done (G. Santantonio is working on related timing work, on hold): a
rebalanced (c') 3-stage split (part of 16 -> 4 into the last stage) to test
whether the 6% disappears; repeated runs to bound the noise; re-optimizing a
subset with the typical libraries.

## 3. Performance (H2)

**Cold-L2 rerun, `accelsim-trace-5110082` (`perf/mxgemm5.cu`).** Each launch
reads a different operand copy (rotation over >= 256 MB, L2 60 MB), median of
9 trials x 20 launches, clock steady at 1980 MHz. Sum over the four Qwen3-8B
linear layers, time relative to our INT8 kernel:

| | INT8 | INT8-k16 | MXINT8 | MX9 | cuBLASLt INT8 |
|---|---:|---:|---:|---:|---:|
| Decode M=16 | 127.0 us | 1.00x | 1.16x | 1.93x | 0.91x |
| Prefill M=4096 | 5.31 ms | 1.02x | 1.67x | 3.99x | 0.20x |

The status report's warm-L2 timing (same buffers back to back) made INT8
decode up to 41% faster (QKV 13.9 vs 19.7 us) and gave 2.14x / 1.26x for
decode; prefill is unaffected. MX9 is 1.8-2.2x INT8 for every M <= 128.
Decode: our INT8 at 47-74% of 2.29 TB/s, cuBLASLt 54-80% (6-14% faster),
MX9 29-43% (issue bound). Prefill: cuBLASLt reaches 1.34-1.56 POPS vs our
0.28-0.34, above the mma.sync k32 ceiling (1.38 POPS), i.e. it uses wgmma;
the prefill ratio compares two mma.sync kernels.

Microbenchmarks (`ubench2`, same job): IMMA.16832 24 cycles, 0.646
instr/cycle/SM (1.38 POPS); IMMA.16816 16 cycles, 0.975 instr/cycle/SM
(1.04 POPS, 75% of the k32 MAC rate). A tensor-bound kernel would pay up to
1.33x for the k16 shape.

Status-report numbers (warm L2): prefill 1.67x (MXINT8) and 3.96x (MX9);
decode (tuned) 1.26x and 2.14x.

**N1 (rejected), `mxgemm-k16-5009676`, `perf/timing_k16.txt`.** NVIDIA's
immaTensorCoreGemm sample compiles to IMMA.16816 only (4,106 k16, no k32).
INT8 issued as k16 (mxgemm4 INT8K16, same smem, no more registers, verified
exact) is only 0-2% slower than k32 INT8 (8% at M=32), so MX9 vs a k16 INT8
baseline is still 2.11x (M=16) to 3.93x (M=4096). The instruction shape does
not explain our 2x gap to the paper's 1.93x; the overhead is the CUDA-core
scaling work. The rerun reproduces the status report (2.12x / 4.00x).

**Simulated hardware scaling, Accel-Sim `SM90_H100`, `accelsim-sim-5111892`
+ `accelsim-sim-5119450`** (traces `accelsim-trace-5110082`, prefill MX9 and
INT8-k16 retraced in `5111873`; `perf/accelsim_analyze.py --launch-cycles 5000`).
Stock tensor unit 12,4 cycles (latency, initiation); calibrated 24,6 for k32
and 16,4 for k16 (ubench2). Stock and calibrated agree within 2% everywhere.

| Calibrated, time / INT8 | measured | simulated | error |
|---|---:|---:|---:|
| qkv16 MXINT8 | 1.13x | 1.45x | +28% |
| qkv16 INT8-k16 | 1.00x | 1.00x | -0% |
| o128 MXINT8 | 1.06x | 1.23x | +16% |
| o128 MX9 | 1.56x | 2.57x | +65% |
| o128 INT8-k16 | 0.99x | 1.03x | +4% |
| o1024 MXINT8 | 1.56x | 1.76x | +13% |
| o1024 MX9 | 3.28x | 4.29x | +31% |
| o1024 INT8-k16 | 1.01x | 1.13x | +11% |

The pre-registered gate (MXINT8 and MX9 within 15% on every shape) FAILS:
simulated MXINT8 and MX9 ratios to INT8 are 13-65% too high. The absolute
times (`accelsim_analyze.py` table 1) put the error in the denominator: MX9,
which is issue bound, is simulated within 2-5% (o128 125.5 vs 122.7 us, o1024
499.3 vs 523.2 us), while the memory- and latency-bound INT8 kernels run
27-38% too fast (MXINT8 16-28%, INT8-k16 19-36%). So the ratios are inflated
by a too-fast baseline, not by the model of the CUDA-core scaling work.
Simulated INT8 decode streams its weights at 87% of the measured 2.29 TB/s,
the H100 at 57%: likely an optimistic memory system (split-K float atomics
may also be too cheap); not isolated. Setup checked against the Accel-Sim
docs: build 7ba54de = head of `dev` (Accel-Sim 2.0, Hopper support), the
`H100-SASS` config files, 132 SMs at 1980 MHz as measured, one kernel per
trace with a cold L2. qkv16 MX9 has no simulated value:
GPGPU-Sim's deadlock check aborts it at cycle 71k (stock and calibrated), and
with the check disabled it did not finish in 3 h (other qkv16 runs: 3 min), so
the simulator hangs on that trace. It does reproduce the one change that
hardware scaling makes, the tensor pipeline: INT8-k16 vs INT8 (different MMA
latency and issue rate, same CUDA-core work) is within 0-11%.

We therefore use the simulator only for the latency sensitivity and anchor
the prediction to measurement: hardware-scaled MX9 = measured INT8-k16 time x
simulated (T_+d / T_+0) + MX9's extra operand bytes at the measured 2.29 TB/s
(additive, conservative).

**Analytic fallback, `perf/analytic_model.py`** (warp instruction counts from
the tracer stats, archived under `accelsim-trace-*/stats/`). T = t0 +
max(T_issue, T_tensor, T_mem), MMA rates from ubench2, bandwidth measured;
least-squares fit on the 12 kernels: t0 = 12.5 us, 1.24 warp-instr/cycle/SM
(31% of issue peak), 1,787 GB/s (78%). RMS error 39%, worst -52% (o128 INT8 is
latency bound: 78.8 us against a 25 us issue bound); minimax or an additive
form fit no better (38-55%). Gate, time / INT8:

| | measured | model | error | warp-instruction ratio |
|---|---:|---:|---:|---:|
| qkv16 MXINT8 / MX9 | 1.13 / 1.84x | 1.35 / 2.01x | +19 / +9% | 1.65 / 2.89x |
| o128 MXINT8 / MX9 | 1.06 / 1.56x | 1.68 / 2.67x | +58 / +71% | 2.01 / 3.50x |
| o1024 MXINT8 / MX9 | 1.56 / 3.28x | 2.58 / 4.71x | +66 / +44% | 2.74 / 5.07x |
| INT8-k16, three shapes | 0.99-1.01x | 1.02-1.09x | +2 to +8% | 1.03-1.10x |

The fallback fails the gate too, worse than the simulator, in the same
direction (both give INT8 too little time relative to MX9): counting
instructions overstates the cost of software scaling,
most likely because the extra CUDA-core instructions fill issue slots that the
INT8 kernel leaves idle while it waits on memory and MMA latency (time ratio
1.06-3.28x against instruction ratio 1.65-5.07x). This is the method behind the
paper's numbers; on our kernels raw instruction ratios overstate software overhead by 1.5-2.2x.
Like the simulator, it reproduces k16 vs k32 (+2 to +8%). Its hardware-scaled
MX9 (INT8-k16 instructions, MX9 bytes): 1.06 / 1.04 / 1.09x INT8 (qkv16 / o128
/ o1024); applied to measured times, a speedup over software MX9 of 1.73 / 1.49
/ 3.01x, within 7% of the anchored 1.66 / 1.54 / 3.24x. Both methods fail on
software scaling and agree on hardware scaling, which needs only the k16 change
they both get right.

| Hardware-scaled MX9 | qkv16 | o128 | o1024 |
|---|---:|---:|---:|
| time / INT8, late shift +0 | 1.11x | 1.01x | 1.02x |
| time / INT8, late shift +1 | 1.11x | 1.02x | 1.00x |
| time / INT8, Avant-Garde +2 | 1.11x | 1.01x | 1.01x |
| speedup vs software MX9 (measured), all three | 1.66x | 1.53-1.54x | 3.21-3.27x |

+1 or +2 cycles of MMA latency changes kernel time by under 2%, inside
simulation noise (+1 is faster than +0 at o1024): Avant-Garde and the late
shift perform the same, so area and power decide between them. The decode
residual (1.11x) is MX9's 12.5% extra operand traffic. Harmonic mean over the
three shapes 1.92x, near the paper's 1.93x, but over a different workload mix
(coincidence, as for decode). Simulated-only speedups vs simulated software
MX9 (2.45x o128, 3.8x o1024) inherit the failed gate and are not used.

**H3 (eager attention), `acc-h3-qwen3-5009656`.** One Qwen3-8B layer, BF16:
8k: projections 4.0 ms, attention GEMMs 3.1, softmax 25.3, other 3.4 (35.8 ms);
32k: 16.5 / 40.4 / 352.9 / 13.2 (423 ms). Residual work f = 0.80-0.96 and the
bound S = 1.03-1.33x. Caveat: the unfused FP32 softmax dominates and is not
what serving uses.

**H3 (fused attention), `h3-fused-5012008`.** Same layer with SDPA
(FlashAttention): 8k: projections 4.0 ms, attention 1.7, other (norms, RoPE,
SiLU*up, residual adds) 3.4 = 37% (9.2 ms); 32k: 16.0 / 25.1 / 13.2 = 24%
(54.3 ms). H3 supported (residual work > 10%), though serving engines fuse
these small operations. Prefill speedup bound vs software-scaled MX9 GEMMs
(GEMM time x1.98 of BF16): projections only 1.35x (8k) / 1.19x (32k) at
s = 1.93, 1.67x / 1.33x at s = 3.96; projections + attention at most
1.59x / 1.71x (s = 1.93) and 2.35x / 2.80x (s = 3.96).

## 4. Status

All experiments are done, including the BF16 reference for N2 and the
analytic performance fallback. Descoped in the report: long-generation tasks,
MX6/MX4, the decode-attention kernel (H2.1). The repository is public.
Remaining before submission: team review, page-limit question to the TA,
poster printing.
