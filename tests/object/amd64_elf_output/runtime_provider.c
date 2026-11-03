__attribute__((visibility("hidden"))) long value = 61;
long provider(void) { return 79; }
long *provider_address(void) { return &value; }
