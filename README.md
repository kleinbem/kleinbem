# Martin Kleinberger

Rust and NixOS systems engineer building **constrained-hardware local LLM inference**, **reproducible AI benchmarks**, and **declarative Linux infrastructure**. Based in Ireland, with 20+ years of prior international enterprise architecture and security delivery across 6 countries in Europe and Asia (Austria, Switzerland, Germany, Portugal, the Philippines, and Ireland).

[kleinbem.dev](https://www.kleinbem.dev) · [Blog](https://www.kleinbem.dev/blog) · [Hugging Face](https://huggingface.co/kleinbem) · [YouTube](https://www.youtube.com/@kleinbem-dev) · [LinkedIn](https://www.linkedin.com/in/martin-kleinberger) · [@kleinbem-dev](https://github.com/kleinbem-dev) · [X](https://x.com/kleinbem)

---

### Local AI, Edge Inference & Open Benchmarks

- **[layerstream-plugin](https://github.com/kleinbem/layerstream-plugin)** — Out-of-core GGUF layer-streaming inference engine and Mesh-LLM v3 plugin built on stock, unpatched `llama.cpp` (CUDA, Vulkan, Metal; dense & sparse MoE with TinyLFU expert caching; 0 MB idle VRAM; native Python & Node.js bindings). Verified on an 8 GB Jetson Orin Nano across 130+ bare-metal runs with hardware power telemetry ([Blog Post](https://www.kleinbem.dev/blog/layerstream-orin-nano-benchmarks) · [HF Space](https://huggingface.co/spaces/kleinbem/layerstream-benchmarks) · [Dataset](https://huggingface.co/datasets/kleinbem/layerstream-orin-nano-benchmarks)).
- **[mesh-distill-plugin](https://github.com/kleinbem/mesh-distill-plugin)** — Idle-GPU Mixture-of-Agents distillation engine (`QLoRA` + worker-draft `DPO`), deterministic SQLite/jq execution verifier, Go/No-Go promotion gate, and Mesh-LLM v3 `model-trainer.v1` plugin. Verified end-to-end on an 8 GB Jetson Orin Nano (`2%` → `36%` strict 3-fixture SQLite pass rate on `Qwen3-4B` `Q4_K_M`, `100%` control retention; [Blog Post](https://www.kleinbem.dev/blog/mesh-distill-plugin-orin-nano) · [HF Model](https://huggingface.co/kleinbem/Qwen3-4B-MoA-Distill-GGUF) · [Dataset](https://huggingface.co/datasets/kleinbem/mesh-moa-distill-v0)).
- **[hf-bench](https://github.com/kleinbem/hf-bench)** — Nix-reproducible `llama.cpp` `imatrix` quantization, exact FP16 logit KL-divergence evaluation, and Jetson Orin Nano INA3221 power/throughput benchmarking ([Edge Pareto Space](https://huggingface.co/spaces/kleinbem/edge-llm-pareto) · [Dataset](https://huggingface.co/datasets/kleinbem/edge-llm-benchmarks)).
- **[asr-to-tool-bench](https://github.com/kleinbem/asr-to-tool-bench)** — Open benchmark evaluating local LLM tool-calling reliability on noisy Whisper/`buzz` voice transcripts vs. clean text across 36 paired scenarios ([HF Space](https://huggingface.co/spaces/kleinbem/asr-to-tool-bench)).
- **[mesh-dev-plugin](https://github.com/kleinbem/mesh-dev-plugin)** — Zero-GPU developer, fault-injection, and live exchange-inspection test plugin (`< 5 MB` RSS) for Mesh-LLM.
- **[meet-cue](https://github.com/kleinbem/meet-cue)** — 100% local Linux meeting copilot (dual-channel PipeWire capture, CPU Whisper STT, and Mesh-LLM streaming cues).

---

### Upstream Open Source

- **[Mesh-LLM](https://github.com/Mesh-LLM/mesh-llm)** & **[Skippy](https://github.com/Mesh-LLM/skippy)** — Active contributor (75 merged PRs across `mesh-llm` and `skippy`): plugin runtime, `exclusive_gpu` handoff, MoA distillation capture (`#3298`), cross-platform reliability, and NixOS packaging. Listed contributor on the AAIF Sandbox proposal.
- **[NixOS / nixpkgs](https://github.com/NixOS/nixpkgs)** — Package maintainer (`maintainers.kleinbem`, 17 merged PRs): added and maintain `mesh-llm`, `skippy-native-runtime`, `nixos/mesh-llm`, `pi-acp`, and co-maintain `buzz-cli`.
- **[ggml-org / llama.cpp](https://github.com/ggml-org/llama.cpp)** — Upstream contributor working on zero-patch tensor enumeration and separate context allocation hooks for out-of-core execution.
- **[Block / Buzz](https://github.com/block/buzz)** — Packaging, NixOS/cross-platform test portability, and embedded Mesh integration fixes.

---

### Declarative Infrastructure & Dev Tooling ([@kleinbem-dev](https://github.com/kleinbem-dev))

- **[nix-gantry](https://github.com/kleinbem-dev/nix-gantry)** — Build once in CI; hosts pull manifests and atomically swap `systemd-nspawn` NixOS containers with no on-host evaluation.
- **[cadre](https://github.com/kleinbem-dev/cadre)** — Private AI teammates running Goose over local inference (Mesh-LLM / Ollama).
- **[revue](https://github.com/kleinbem-dev/revue)** — Nix-native AI PR code review engine with multi-provider fallback and Forgejo support.
- **[nix-detour](https://github.com/kleinbem-dev/nix-detour)** — Pin broken unstable packages or consume open `nixpkgs` PRs cleanly until upstream merges.
- **[attic-ui](https://github.com/kleinbem-dev/attic-ui)** — Web UI and binary store inspector for Attic Nix caches.
- **[coderabbit-steward](https://github.com/kleinbem-dev/coderabbit-steward)** — Coverage map, scheduler, and findings steward for CodeRabbit OSS.

---

### Stack

- **Systems & AI:** Rust, C++/FFI (`llama.cpp`, `PyO3`, `napi-rs`), CUDA (`sm_87` Jetson Orin), Vulkan, Metal, MCP / ACP
- **Infrastructure:** Nix / NixOS, OpenWrt, OpenTofu, Disko, `sops-nix`, `systemd-nspawn`, Jujutsu (`jj`)
- **Web & Tooling:** TypeScript, SvelteKit, Python, Bash

**Contact:** `martin.kleinberger@kleinbem.dev` · [kleinbem.dev](https://kleinbem.dev)
