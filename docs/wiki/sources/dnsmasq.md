# dnsmasq

- Man page: `dnsmasq(8)`, https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html
- ArchWiki: https://wiki.archlinux.org/title/Dnsmasq
- Purpose: lightweight DNS forwarder/cache, DHCPv4/v6, PXE/TFTP server.

## Captive portal / bypass relevance
- Can be used as local DNS forwarder; useful to control DNS resolution.
- Can serve local `/etc/hosts` entries or custom DNS records.
- In captive portal scenarios, controlling DNS can help with detection or redirect handling in some setups; also useful to point to local proxies.
- Can be configured to forward to specific upstream DNS or to handle split DNS.

## NixOS notes
- NixOS has `services.dnsmasq` options (see NixOS manual). Configuration can be declarative.
- Often used alongside NetworkManager or as standalone.
