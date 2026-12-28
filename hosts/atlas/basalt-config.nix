# Basalt-Ada JSON configuration for the official Qwen4-35B-A3B NVFP4 pack.
{
  basalt.settings = {
    version = 2;
    models = [
      {
        model = "/var/lib/basalt/models/Qwen4-35B-A3B-NVFP4.basalt";
        alias = "local";
        max-context = 524288;
        kv = "nvfp4";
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
      conversation-cache-mib = 4096;
      conversation-cache-disk-mib = 32768;
    };
    server = {
      port = 8080;
      host = "0.0.0.0";
      allowed-host = "*";
      totals-file = "/var/lib/basalt/config.totals.json";
    };
  };
}
