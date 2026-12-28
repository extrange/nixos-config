# llama-server router presets for atlas.
# Router options (host/port/logging/metrics/models-max) come from the NixOS
# llama-cpp service. Only one model loads at a time (--models-max 1); models
# without load-on-startup are loaded on demand when requested by name.
# The preset exposed as `local` is chosen via `llamaCpp.model` in config.nix.
{
  llamaCpp.presets = {
    "*" = {
      dedup-cache-models = true;
    };

    # ~1K pp, 80t/s decode
    nemochonk = {
      hf-repo = "ISTA-DASLab/NemoChonk-Nano-95B-A7B-Preview-GSQ-RCO-GGUF:IQ2_XXS";

      # Speculative decoding makes the model slower; probably due to union cold reads
      # when verifying the draft, so it's disabled.
      # spec-type = "draft-mtp";
      # spec-draft-n-max = 2;
      # spec-draft-sampling = "probabilistic";
      # spec-draft-ngl = "all";

      moe-cache-fit = true; # VRAM is used as an expert cache
      load-mode = "none"; # All experts in pinned host RAM

      # Vision projector loaded from the HF repo's Q8_0 mmproj, kept on CPU to
      # preserve VRAM for the MoE cache.
      mmproj-offload = false;

      # Placement / context / KV cache
      ctx-size = 524288;
      parallel = 2;
      kv-unified = true;
      n-gpu-layers = "all";
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";

      # Prompt caches (small RAM cache: host experts + CPU mmproj take most of 32 GB)
      cache-ram = 4096;
      cache-disk = "/var/cache/llama-cpp/prompts";
      cache-disk-max-size = 20480;
    };

    # 2500t/s pp, 150t/s decode 256k context
    qwen4-35b = {
      hf-repo = "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ4_XS";

      moe-cache-fit = true;
      load-mode = "none";
      ubatch-size = 2048;

      # Speculative decoding
      spec-type = "draft-mtp";
      spec-draft-n-max = 2;
      spec-draft-sampling = "probabilistic";

      # Placement / context / KV cache
      mmproj-offload = false;
      ctx-size = 262144;
      parallel = 2;
      kv-unified = true;
      n-gpu-layers = "all";
      cache-type-k = "q8_0";
      cache-type-v = "q4_0";

      # ggml-org/llama.cpp#16842
      image-min-tokens = 1024;

      # Prompt caches
      cache-ram = 4096;
      cache-disk = "/var/cache/llama-cpp/prompts";
      cache-disk-max-size = 20480;

      # Runtime
      threads = 8;
      jinja = true;
    };

    # ~1.3k pp, 120t/s decode
    muse-glimmer = {
      hf-repo = "AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF:IQ3_S_RCO";
      spec-draft-hf = "ISTA-DASLab/Muse-Glimmer-1.5-30B-GSQ-RCO-GGUF:Q4_K";

      # Speculative decoding
      spec-type = "draft-dflash2";
      spec-draft-n-max = 4;
      spec-draft-sampling = "probabilistic";

      # Placement / context / KV cache
      mmproj-offload = false;
      # Shared KV pool: 4 slots share 262,144 tokens (64k each when all four are full).
      ctx-size = 262144;
      parallel = 4;
      kv-unified = true;
      ubatch-size = 512;
      n-gpu-layers = "all";
      cache-type-k = "q8_0";
      cache-type-v = "q4_0";

      # Prompt caches
      cache-ram = 8192;
      cache-disk = "/var/cache/llama-cpp/prompts";
      cache-disk-max-size = 20480;

      # Runtime
      threads = 8;
      jinja = true;
      image-max-tokens = 4096;

      # The model template injects "Current date: <today>" via strftime_now(), which
      # changes the system prompt every day and invalidates the KV/prompt cache.
      # An empty current_date removes that line. To keep a fixed date instead, use
      # e.g. {"current_date": "2026-12-26"}.
      chat-template-kwargs = ''{"current_date": ""}'';
    };
  };
}
