# Inkling-2-Mini on AMD Ryzen AI 9 HX 370 (TriHelix v2.2)

Zero-config OpenAI-compatible inference recipe for [`thinkingmachines/Inkling-2-Mini`](https://huggingface.co/thinkingmachines/Inkling-2-Mini) (`inkling2_loop`, 24 physical layers looped 3× to 48 visits, 128 experts/layer, `H=2304`, `200K` vocab) + [`incoai/Inkling-2-Mini-DFlash2`](https://huggingface.co/incoai/Inkling-2-Mini-DFlash2) running on **TriHelix v2.2**.

## Verified Artifacts & Accuracy
- **Target Checkpoint:** `Inkling-2-Mini-v2.xdna` (**17.80 GB**, `786/786` `4096B`-aligned, `FNV-1a` `0xd95b08fdbc7839f5`)
  - Layers `0..19` routed experts: WHT-128 rotated `IRON INT4` + `Planar Q8_BF16` tails (`avg_cos = 0.996275`)
  - Dense attention, loop controls, `200K` LM head, & layers `20..23`: lossless `Planar Q8_BF16`
- **Drafter Checkpoint:** `Inkling-2-Mini-DFlash2.xdna` (**503.50 MB**, `66/66` `4096B`-aligned, `FNV-1a` `0x31d2bb8d825c722b`)
- **Exact FP32 `eval-kl-inkling2` (597 predictions):**
  - `Mean KL = 0.006067 nats` | `Median = 0.001255` | `P95 = 0.025174`
  - `Ref PPL = 3.9766` vs `Cand PPL = 3.9870` (`dPPL = +0.0105`)
  - `Top-1 Agreement = 97.65%` | `Top-5 Agreement = 100.00%`

## Verified HX 370 Speed (Zen 5 AVX-512 VNNI, `TRIHELIX_THREADS=8`)
- **Pure `B=1` AR (`DFLASH=0`):** **`11.51 tok/s`** decode (`1.94 s` 28-tok prefill, `0.09 s` mmap load)
- **`DFlash2` Speculative (`DFLASH=1`, 100% bit-exact greedy parity):**
  - Prose (`auto`): **`12.03 tok/s`** (`alpha=1.27`, `avg_w=1.81`)
  - Code (`auto`): **`14.15 tok/s`** (`alpha=2.28`, `avg_w=2.81`)
  - Math (`W=3`): **`14.11 tok/s`** (`alpha=2.19`, `avg_w=3.00`)

## Quick Start
```bash
chmod +x start.sh stop.sh
PORT=8080 ./start.sh      # or .\start.ps1 on Windows PowerShell
curl -s http://127.0.0.1:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"inkling-2-mini","messages":[{"role":"user","content":"Hello!"}],"max_tokens":64}'
./stop.sh
```

### Environment Variables
| Variable | Default | Purpose |
|---|---|---|
| `PORT` / `HOST` | `8080` / `0.0.0.0` | OpenAI HTTP/SSE bind port and host |
| `MODEL_DIR` | `./models/inkling-2-mini` | Local directory for `.xdna` files |
| `DFLASH` | `1` | Enable `DFlash2` speculative decoding (`0` to disable) |
| `TRIHELIX_THREADS` | `8` | Zen 5 thread pool size |
| `TRIHELIX_DFLASH_MAX_W` | `3` | Max `DFlash2` draft width (`1..7`) |

## License & Credits
Recipe scripts and docs are MIT. Powered by **TriHelix** (MIT). Base model weights: [`thinkingmachines/Inkling-2-Mini`](https://huggingface.co/thinkingmachines/Inkling-2-Mini). Drafter weights: [`incoai/Inkling-2-Mini-DFlash2`](https://huggingface.co/incoai/Inkling-2-Mini-DFlash2).
