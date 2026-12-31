#include "bench.h"

#include <tunnel_netif.h>

void
bench_tunnel(void)
{
#if CONFIG_HOMEHUB_TUNNEL
  ip4_addr_t ip, mask, gateway;
  ip4addr_aton("10.42.0.1", &ip);
  ip4addr_aton("255.255.255.0", &mask);
  ip4addr_aton("10.42.0.2", &gateway);
  say("{\"tunnel\":%s}\n", tunnel_netif_start(&ip, &mask, &gateway) ? "true" : "false");
#else
  say("{\"tunnel\":false}\n");
#endif
}
