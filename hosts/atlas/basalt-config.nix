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
        reasoning-budget-tokens = 262144;
        answer-room = "auto";
      }
    ];
    engine = {
      resident-experts = true;
      resident-budget-gib = 12;
      ram-reserve-mib = 2048;
      expert-profile-save = "/var/lib/basalt/models/Qwen4-35B-A3B-NVFP4.prof";
      expert-profile-save-every = 1;
      conversation-cache-mib = 4096;
      conversation-cache-disk-mib = 131072;
      prefill-cpu-share = 0.6;
    };
    server = {
      port = 8080;
      host = "0.0.0.0";
      allowed-host = [
        "100.99.130.122"
        "zephyr"
        "zephyr.tail96daa.ts.net"
        "100.118.239.100"
        "atlas"
        "atlas.tail96daa.ts.net"
        "127.0.0.1"
      ];
      request-lines = true;
      totals-file = "/var/lib/basalt/config.totals.json";
    };
  };
}
