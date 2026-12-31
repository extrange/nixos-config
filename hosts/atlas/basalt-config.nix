# Basalt-Ada model configurations for atlas.
# Select the active configuration with `basalt.config` in config.nix.
{
  basalt.configs = {
    # Qwen3.8-Flash-Next UD-IQ1_S.
    qwen38 = {
      version = 2;
      models = [
        {
          model = "/var/lib/basalt/models/Qwen3.8-FN-UD-IQ1_S.basalt";
          alias = "local";
          max-context = 262144;
          kv = "int8";
          vision = "dynamic";
          spec = 8;
          fit-max-tokens = true;
          reasoning-effort = "xhigh";
          temperature = 1.0;
          top-p = 0.95;
          top-k = 20;
          max-running = 1;
          min-p = 0.0;
          presence-penalty = 0.0;
          repetition-penalty = 1.0;
        }
      ];
      engine = {
        resident-experts = true;
        expert-profile-save = "/var/lib/basalt/models/Qwen3.8-FN-UD-IQ1_S.prof";
        conversation-cache-mib = 0;
        conversation-cache-disk-mib = 32768;
      };
      server = {
        port = 8080;
        host = "0.0.0.0";
        allowed-host = "*";
        totals-file = "/var/lib/basalt/config.totals.json";
      };
    };

    # Qwen4-35B-A3B Official NVFP4.
    #
    # Why Basalt outperformed llama.cpp on Qwen4:
    # - Speculative decoding: Basalt had much higher draft acceptance
    #   (~60%+ vs ~20% for llama.cpp), so drafting paid off more.
    # - Decode throughput:
    #     Basalt, no speculative decoding:      ~120 tok/s
    #     llama.cpp, no speculative decoding:   ~100 tok/s
    #     llama.cpp, with speculative decoding: ~150 tok/s
    #     Basalt, with speculative decoding:    ~200 tok/s
    # - Prefill: Qwen4-specific kernels and dynamic micro-batching,
    #   versus llama.cpp's fixed batch sizing.
    qwen4-35b = {
      version = 2;
      models = [
        {
          model = "/var/lib/basalt/models/Qwen4-35B-A3B-NVFP4.basalt";
          alias = "local";
          max-context = 768 * 1024;
          kv = "int8";
          vision = "dynamic";
          spec = 8;
          fit-max-tokens = true;
          reasoning-effort = "xhigh";
          temperature = 1.0;
          top-p = 0.95;
          top-k = 20;
          max-running = 2;
          min-p = 0.0;
          presence-penalty = 0.0;
          repetition-penalty = 1.0;
        }
      ];
      engine = {
        resident-experts = true;
        resident-budget-gib = 12;
        expert-profile-save = "/var/lib/basalt/models/Qwen4-35B-A3B-NVFP4.prof";
        conversation-cache-mib = 8192;
        conversation-cache-disk-mib = 131072;
      };
      server = {
        port = 8080;
        host = "0.0.0.0";
        allowed-host = "*";
        totals-file = "/var/lib/basalt/config.totals.json";
      };
    };
  };
}
