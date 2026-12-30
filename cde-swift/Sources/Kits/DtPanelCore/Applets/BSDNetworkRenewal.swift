/// The part of the work of root that is the same whenever FreeBSD moves to
/// another Wi-Fi network: without it dhclient asks for its old address again
/// and the gateway of the old network stays.
///
/// $1 is the interface. No newline and no "!": the shell of root may be csh.
enum BSDNetworkRenewal {
    /// Before the change: the lease, the address, the gateway and the name
    /// servers of the old network go away. An address that the user has set
    /// by hand stays.
    static let forget = [
        #"dhcp=$( { /usr/sbin/sysrc -n "ifconfig_$1" || /usr/sbin/sysrc -n ifconfig_DEFAULT; } 2>/dev/null | grep -ci dhcp)"#,
        #"pgrep -f "^dhclient: $1" >/dev/null && dhcp=1"#,
        #"if [ "$dhcp" -gt 0 ]; then /usr/sbin/service dhclient stop "$1" >/dev/null 2>&1; pkill -f "^dhclient: $1"; rm -f "/var/db/dhclient.leases.$1"; old=$(/sbin/route -n get -inet default 2>/dev/null | sed -n "s/^ *interface: *//p"); "#
            // One left by a cable that was pulled out is in the way too.
            + #"if [ "$old" = "$1" ] || /sbin/ifconfig "$old" 2>/dev/null | grep -q "status: no carrier"; then /sbin/route -n delete -inet default >/dev/null 2>&1; fi; "#
            + #"for a in $(/sbin/ifconfig "$1" inet | sed -n "s/^[[:space:]]*inet \([0-9.]*\).*/\1/p"); do /sbin/ifconfig "$1" inet "$a" delete; done; "#
            + #"[ -x /sbin/resolvconf ] && /sbin/resolvconf -d "$1" 2>/dev/null; fi"#,
    ]

    /// After the change: waits for the connection, then for an address and a
    /// gateway, and tells them. `isNew` is a test that the connection is the
    /// one asked for.
    static func obtain(isNew: String = "true") -> [String] {
        [
            #"echo "Connecting...""#,
            #"up=0; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do s=$(/usr/sbin/wpa_cli -i "$1" status 2>/dev/null); if echo "$s" | grep -q "^wpa_state=COMPLETED" && "#
                + isNew + #"; then up=1; break; fi; sleep 1; done"#,
            // devd may have started dhclient by now; then these do nothing.
            #"if [ $up = 1 ] && [ "$dhcp" -gt 0 ]; then /usr/sbin/service dhclient start "$1" >/dev/null 2>&1 || /sbin/dhclient "$1" >/dev/null 2>&1; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do /sbin/route -n get -inet default >/dev/null 2>&1 && break; sleep 1; done; fi"#,
            #"if [ $up = 1 ]; then echo "Connected."; else echo "No connection to the network: wrong password or a weak signal?"; fi"#,
            #"/sbin/ifconfig "$1" inet | sed -n "s/^[[:space:]]*inet \([0-9.]*\).*/Address: \1/p""#,
            #"/sbin/route -n get -inet default 2>/dev/null | sed -n "s/^ *gateway: */Gateway: /p; s/^ *interface: */Through: /p""#,
        ]
    }
}
