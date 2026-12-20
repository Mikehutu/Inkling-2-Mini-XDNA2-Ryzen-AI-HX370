# Inkling-2-Mini on AMD Ryzen AI 9 HX 370 (TriHelix v1.0.5)

Run [`thinkingmachines/Inkling-2-Mini`](https://huggingface.co/thinkingmachines/Inkling-2-Mini) + [`incoai/Inkling-2-Mini-DFlash2`](https://huggingface.co/incoai/Inkling-2-Mini-DFlash2) locally on **TriHelix v1.0.5** (**Windows 11** or **native Linux x86_64**) as an OpenAI-compatible server.

---

## Quick Start (2 Commands, Zero Python)

1. Clone this recipe and start the server:
   ```powershell
   git clone https://github.com/Mikehutu/Inkling-2-Mini-XDNA2-Ryzen-AI-HX370.git
   cd Inkling-2-Mini-XDNA2-Ryzen-AI-HX370
   .\start.ps1              # Windows PowerShell
   ./start.sh               # Native Linux x86_64 or WSL2
   ```
   The script detects your OS, downloads `trihelix-win-x64.zip` (Windows/WSL2) or `trihelix-linux-x64.tar.gz` (native Linux), pulls the `.xdna` weights from `hutubros-lab/Inkling-2-Mini-XDNA2`, and opens `http://127.0.0.1:8080/v1`.

2. Test the live endpoint:
   ```bash
   curl -s http://127.0.0.1:8080/v1/chat/completions \
     -H "Content-Type: application/json" \
     -d '{"model":"inkling-2-mini","messages":[{"role":"user","content":"Hello!"}],"max_tokens":64}'
   ```

3. Stop the server cleanly anytime:
   ```powershell
   .\stop.ps1               # Windows PowerShell
   ./stop.sh                # Native Linux x86_64 or WSL2
   ```

---

## How It Works (Plain English + Technicals)

- **Looped Layers (`24` physical → `48` passes):** Instead of storing 48 separate layers in RAM, Inkling-2-Mini runs its 24 physical layers (`128` experts/layer, `H=2304`, `200K` vocab) three times in a loop. You get deeper reasoning without tripling memory usage.
- **Smart Mixed Precision (`17.80 GB`):** Layers `0..19` routed experts use `WHT-128` rotated `IRON INT4` + `Planar Q8_BF16` tails (`avg_cos = 0.996275`), while dense attention, loop controls, the `200K` LM head, and layers `20..23` stay in lossless `Planar Q8_BF16`.
- **`DFlash2` Speculative Drafting (`504 MB`):** A fast helper drafts `1–3` tokens ahead, and the main model verifies them in one pass. You get **`100%` bit-exact greedy parity** with standard decoding, just faster.
- **Zen 5 AVX-512 VNNI (`TRIHELIX_THREADS=8`):** Uses 8 Zen 5 threads by default to avoid Windows spinlock contention.

---

## Verified Quality & Speed

### Exact FP32 `eval-kl-inkling2` (`597` predictions)

| Metric | Value |
|---|---:|
| `Mean KL(P_ref \|\| Q)` | **`0.006067 nats`** |
| `Median KL` | **`0.001255 nats`** |
| `P95 KL` | `0.025174 nats` |
| `Ref PPL` vs `Cand PPL` | `3.9766` vs `3.9870` (`dPPL = +0.0105`) |
| `Top-1 Agreement` | **`97.65%`** |
| `Top-5 Agreement` | **`100.00%`** |

### Verified HX 370 Speed (`TRIHELIX_THREADS=8`)

- **Pure `B=1` AR (`DFLASH=0`):** **`11.51 tok/s`** decode (`1.94 s` 28-tok prefill, `0.09 s` mmap load)
- **`DFlash2` Speculative (`DFLASH=1`, `100%` bit-exact greedy parity):**
  - Prose (`auto`): **`12.03 tok/s`** (`alpha=1.27`, `avg_w=1.81`)
  - Code (`auto`): **`14.15 tok/s`** (`alpha=2.28`, `avg_w=2.81`)
  - Math (`W=3`): **`14.11 tok/s`** (`alpha=2.19`, `avg_w=3.00`)

---

## Prerequisites & Environment Variables

- **Windows 11:** Microsoft Visual C++ 2015–2022 Redistributable (x64) and an AVX-512 VNNI CPU (Zen 4/5).
- **Native Linux x86_64:** Any x86_64 Linux machine with AVX-512 VNNI (Zen 4/5). Because Inkling-2-Mini runs on Zen 5 AVX-512 by default (`cpu` mode), `/dev/accel/accel0` is not required.

| Variable | Default | Purpose |
|---|---|---|
| `PORT` / `HOST` | `8080` / `0.0.0.0` | OpenAI HTTP/SSE bind port and host |
| `MODEL_DIR` | `./models/inkling-2-mini` | Local directory for `.xdna` files |
| `HF_REPO` | `hutubros-lab/Inkling-2-Mini-XDNA2` | Hugging Face repo for auto-download |
| `AUTO_DOWNLOAD` | `1` | Auto-download TriHelix + weights (`0` to disable) |
| `TRIHELIX_RELEASE_URL` | `v1.0.5` GitHub Release bundle | Override release bundle URL (`.zip` on Windows/WSL2, `.tar.gz` on Linux) |
| `DFLASH` | `1` | Enable `DFlash2` speculative decoding (`0` to disable) |
| `TRIHELIX_KV_QUANT` | `f16` | KV cache format: `f16` keeps exact baseline KL parity; `q8` enables block-32 `Q8_32` compression (~47% smaller KV cache) |
| `TRIHELIX_THREADS` | `8` | Zen 5 thread pool size |
| `TRIHELIX_DFLASH_MAX_W` | `3` | Max `DFlash2` draft width (`1..7`) |

## License & Credits

Recipe scripts and docs are MIT. Powered by [**TriHelix v1.0.5**](https://github.com/Mikehutu/trihelix) (MIT). Base model weights: [`thinkingmachines/Inkling-2-Mini`](https://huggingface.co/thinkingmachines/Inkling-2-Mini) (Apache-2.0). Drafter weights: [`incoai/Inkling-2-Mini-DFlash2`](https://huggingface.co/incoai/Inkling-2-Mini-DFlash2) (Apache-2.0).
