-- The R3 shader passes in execution order (G3_PLAN §10.3). Data only.
return {
  passes = { "composite", "bloom_blur", "bloom_down", "bloom_add", "crt" },
}
