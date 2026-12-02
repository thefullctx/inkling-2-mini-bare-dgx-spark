<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/bare-wordmark-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="assets/bare-wordmark.svg">
    <img src="assets/bare-wordmark.svg" alt="BARE" width="220">
  </picture>
</p>

# Inkling-2-Mini on a Single NVIDIA DGX Spark (BARE v0.4 + DFlash2)

Zero-Python, zero-Docker, **100% lossless** single-node recipe for serving **[thinkingmachines/Inkling-2-Mini](https://huggingface.co/thinkingmachines/Inkling-2-Mini)** (26B looped MoE, 3.4B active) with **[incoai/Inkling-2-Mini-DFlash2](https://huggingface.co/incoai/Inkling-2-Mini-DFlash2)** speculative decoding on **1× NVIDIA DGX Spark (GB10 `sm_121a`)**, powered by **[BARE](https://github.com/thefullctx/bare-engine)** (a single ~11 MB Rust + CUDA binary).

![BARE v0.4 Benchmark Card](benchmarks/bare-v0.4-benchmark.png)

> **Highlights vs. Tuned SGLang + DFlash2 on the Same 1× DGX Spark (100% Lossless Target Verification):**
> * **Cold Boot Time:** `~5 min` container warmup → **2.22 seconds**
> * **2K Cold Prefill:** **502–607 ms (`3,872–3,989 tok/s`)** · **8.5K Prefill:** **2.21 s (`3,867 tok/s`)** *(native Blackwell `m16n8k64` FP4 `fouroversix_mae` + MXFP8 Tensor Cores)*
> * **Single-Stream Code Decode (`temp=0`):** `61.8 tok/s` (SGLang+DFlash2) → **90.8 tok/s** (Chat Rust, `effort=none`) / **128.9 tok/s** (Raw Code) / **140.3 tok/s** (Copy & Edit)
> * **Single-Stream Prose & Long-Context Decode (`temp=0`):** **79.0 tok/s** (2K Prose) · **110.7 tok/s** (8.5K Context)
> * **Strict Structured `json_schema` Decode:** **72.6 tok/s** *(speculative `DFlash2` + $O(1)$ GPU `argmax` fast-path, byte-identical JSON)*
> * **8-Lane Continuous Batching (`262K` Paged KV Pool):** **109.9 tok/s** (8 distinct prompts) · **188.6 tok/s** (shared-routing / `n=8` choices)
> * **Unified RAM Footprint:** **~21–24 GiB** (`~100 GiB` free on 128 GB Spark!) + zero-copy `O_DIRECT` **NVMe SSD Prefix Cache Tier** (`53.8 ms` restore for 260 MiB state, 0 differing bytes)
> * **Agent Ready:** Native OpenAI `/v1/chat/completions` + native Anthropic **`/v1/messages`** (direct **Claude Code** support) + stateless tool-refusal loop guard.
>
> Companion Spark recipes: [inkling-2-mini-sglang-dgx-spark](https://github.com/thefullctx/inkling-2-mini-sglang-dgx-spark) · [inkling-2-mini-vllm-dgx-spark](https://github.com/thefullctx/inkling-2-mini-vllm-dgx-spark) · Engine repo: [bare-engine](https://github.com/thefullctx/bare-engine)

---

## DGX Spark Comparison (`thinkingmachines/Inkling-2-Mini`, Lossless Target Math)

| Metric (1× DGX Spark / GB10) | Stock SGLang + DSpark | Tuned SGLang + DFlash2 (`fa4`) | **BARE v0.4 (`DFlash2 + FP8`)** |
| :--- | :---: | :---: | :---: |
| **Runtime Stack** | Docker + Python + PyTorch | Docker + Python + PyTorch | **Single 11 MB Rust/CUDA binary** |
| **Cold Boot to `/health` 200** | ~3–5 min | ~3–5 min | **2.22 s** |
| **Unified Memory Used (`c=1`)** | 62.7 GiB | 66.8 GiB | **~23 GiB (~99 GiB free)** |
| **Single-Stream Decode (`temp=0`)** | 45.2 tok/s | 61.8 tok/s | **79.0** *(prose)* · **90.8–128.9** *(code)* · **140.3** *(copy)* |
| **Long-Context Decode (`temp=0`)** | 40.0 tok/s | 61.1 tok/s | **110.7 tok/s** *(8.5K–21K)* |
| **Multi-Stream Aggregate (`temp=0`)** | 87.6 tok/s (`c=4`) | 122.3 tok/s (`c=4`) | **109.9–188.6 tok/s** (`8` lanes, `262K` KV) |
| **Structured `json_schema` (`temp=0`)** | — | — | **72.6 tok/s** *(speculative)* |
| **NVMe SSD Prefix Cache Tier** | No | No | **Yes (`O_DIRECT` zero-copy, `53.8 ms` restore)** |
| **Anthropic `/v1/messages` (Claude Code)** | Proxy needed | Proxy needed | **Native built-in** |

---

## Quick Start

```bash
export PATH="$HOME/.local/bin:$PATH"
curl -fsSL https://raw.githubusercontent.com/thefullctx/bare-engine/master/install.sh | bash
git clone https://github.com/thefullctx/inkling-2-mini-bare-dgx-spark.git
cd inkling-2-mini-bare-dgx-spark
cp .env.example .env   # set BARE_API_KEY before exposing the server on a LAN
./start.sh
```

*(First launch automatically downloads `thinkingmachines/Inkling-2-Mini` and `incoai/Inkling-2-Mini-DFlash2` if not already cached in `~/.cache/huggingface`.)*

Manage the server and inspect live Prometheus + SSD cache stats:

```bash
./status.sh
./logs.sh
./stop.sh
```

### Persistent `systemd` User Service

```bash
mkdir -p ~/.config/systemd/user
cp systemd/inkling2-mini-bare.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now inkling2-mini-bare.service
loginctl enable-linger "$USER"
```

---

## Connect Coding Agents

### 1. Claude Code (Native Anthropic `/v1/messages`)
```bash
ANTHROPIC_BASE_URL=http://127.0.0.1:8080 \
ANTHROPIC_API_KEY=bare-local \
claude --model thinkingmachines/Inkling-2-Mini
```

### 2. OpenCode / Aider / Open WebUI (`/v1/chat/completions`)
Point `base_url` at `http://<spark-ip>:8080/v1` with model `thinkingmachines/Inkling-2-Mini`.
- Set `"reasoning_effort": "none"` (or Anthropic `thinking: {"type": "disabled"}`) for zero-thinking instant code generation (`91–129 tok/s`), or `"low"` / `"medium"` / `"high"` for explicit `<|content_thinking|>` reasoning traces.

---

## Configuration Knobs (`.env`)

| Variable | Default | Description |
| :--- | :---: | :--- |
| `BARE_BIN` | `bare` | Path to the compiled `bare` binary |
| `BARE_MODEL` | `thinkingmachines/Inkling-2-Mini` | Hugging Face repo ID or local snapshot path |
| `BARE_HOST` / `BARE_PORT` | `0.0.0.0` / `8080` | Bind address and port |
| `BARE_API_KEY` | empty | Optional bearer / `x-api-key` secret |
| `BARE_CORS_ORIGIN` | empty | Optional allowed browser origin |
| `BARE_DRAFTER` | `dflash2` | `dflash2` (recommended), `dspark`, local drafter path, or empty for plain decode |
| `BARE_DRAFT_STEPS` | `auto` | Adaptive draft length (`auto`) or fixed `1..7` |
| `BARE_FP8_DENSE` | `1` | `1` enables E4M3 FP8 trunk + LM head; `0` keeps pure BF16 |
| `BARE_BATCH_LANES` | `1` | `1` = max single-agent speed; `2..8` = multi-lane continuous batching (`262K` paged KV pool) |
| `BARE_MAX_MEM_GB` | empty | Optional unified memory cap in GiB (e.g. `64`) |
| `BARE_SSD_CACHE_DIR` | `~/.cache/bare/inkling-ssd` | Directory for zero-copy `O_DIRECT` NVMe SSD prefix cache tier |
| `BARE_SSD_CACHE_GB` | `32` | Disk budget in GiB for `.bssd` prefix cache files |

## License
This recipe is licensed under Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Model weights have their own licenses.
