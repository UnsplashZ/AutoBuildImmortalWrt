#!/bin/sh
# First-boot configuration for Phicomm N1 as a home bypass router.
# The workflow substitutes the management IP and main router IP before building.

# config_generate normally runs before uci-defaults and creates network.lan (br-lan).
# Only create it here as a fallback.
if ! uci -q get network.lan >/dev/null; then
	uci set network.lan=interface
	uci set network.lan.device='eth0'
fi
uci -q get dhcp.lan >/dev/null || uci set dhcp.lan=dhcp

uci -q batch <<-EOF
	set network.lan.proto='static'
	set network.lan.ipaddr='@BYPASS_IP@'
	set network.lan.netmask='255.255.255.0'
	set network.lan.gateway='@MAIN_ROUTER_IP@'
	set network.lan.dns='@MAIN_ROUTER_IP@'
	set network.lan.delegate='0'
	delete network.lan.ip6assign

	# Client-only IPv6 interface on @lan so N1 itself (momo/sing-box outbounds,
	# Tailscale, etc.) can reach IPv6 via the main router without delegating prefixes.
	# Works with both SLAAC and stateful DHCPv6 (including N1-only static leases);
	# switch lan6 to proto='static' in LuCI if manually assigning a fixed IPv6 address.
	set network.lan6=interface
	set network.lan6.device='@lan'
	set network.lan6.proto='dhcpv6'
	set network.lan6.reqaddress='try'
	set network.lan6.reqprefix='no'
	set network.lan6.delegate='0'
	set network.lan6.sourcefilter='0'
	set network.lan6.peerdns='0'
	commit network

	set dhcp.lan.ignore='1'
	set dhcp.lan.dhcpv4='disabled'
	set dhcp.lan.dhcpv6='disabled'
	set dhcp.lan.ra='disabled'
	set dhcp.lan.ndp='disabled'
	# Upstream DNS is the main router on the LAN; allow it to return LAN addresses,
	# avoid taking over DHCP/DNS authority, and keep host /etc/resolv.conf pointing
	# at the main router so momo can resolve subscription URLs during restarts.
	set dhcp.@dnsmasq[0].rebind_protection='0'
	set dhcp.@dnsmasq[0].authoritative='0'
	set dhcp.@dnsmasq[0].dns_redirect='0'
	set dhcp.@dnsmasq[0].localuse='0'
	commit dhcp

	set firewall.@defaults[0].input='ACCEPT'
	set firewall.@defaults[0].output='ACCEPT'
	set firewall.@defaults[0].forward='ACCEPT'
	set firewall.@defaults[0].flow_offloading='0'
	set firewall.@defaults[0].flow_offloading_hw='0'
	set firewall.@defaults[0].fullcone='0'
	set firewall.@defaults[0].fullcone6='0'
	commit firewall
EOF

# Remove unused WAN sections (single-NIC bypass router).
for section in network.wan network.wan6 dhcp.wan; do
	uci -q delete "${section}"
done
uci -q commit network
uci -q commit dhcp

# Attach lan6 to the lan firewall zone (avoiding duplicate entries).
lan_zone=""
idx=0
while uci -q get "firewall.@zone[${idx}]" >/dev/null; do
	if [ "$(uci -q get "firewall.@zone[${idx}].name")" = "lan" ]; then
		lan_zone="firewall.@zone[${idx}]"
		break
	fi
	idx=$((idx + 1))
done
if [ -n "${lan_zone}" ]; then
	case " $(uci -q get "${lan_zone}.network") " in
		*" lan6 "*) ;;
		*)
			uci -q add_list "${lan_zone}.network=lan6"
			;;
	esac
	# Single-arm bypass router: enable IPv4 masquerade and MSS clamping on lan
	# to avoid asymmetric routing for non-proxied / Tailscale subnet traffic
	# and PPPoE MTU issues. Does not affect IPv6 (fw4 uses masq6 separately).
	uci -q set "${lan_zone}.masq=1"
	uci -q set "${lan_zone}.mtu_fix=1"
	uci -q commit firewall
fi

# Tune momo defaults for IPv4-only LAN bypass + dual-stack outbound subscriptions.
if uci -q get momo.config >/dev/null; then
	uci -q batch <<-EOF
		set momo.config.scheduled_restart='1'
		set momo.config.scheduled_restart_cron='0 5 * * *'
		set momo.procd.rlimit_nofile_soft='65536'
		set momo.procd.rlimit_nofile_hard='65536'
		set momo.proxy.ipv6_proxy='0'
		set momo.proxy.ipv6_dns_hijack='0'
		set momo.proxy.fake_ip_ping_hijack='0'
		set momo.log.clear_at_stop='0'
		commit momo
	EOF
fi

# The community Tailscale UI expects service_enabled/disable_magic_dns, while the
# official package's default config does not define them. Keep the service enabled
# and MagicDNS off by default so Tailscale does not take over dnsmasq/momo DNS.
if uci -q get tailscale.settings >/dev/null; then
	uci -q set tailscale.settings.service_enabled='1'
	uci -q set tailscale.settings.disable_magic_dns='1'
	uci -q commit tailscale
fi

exit 0
